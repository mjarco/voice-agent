import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/money_words.dart';

/// Runs a write to the household ledger, says what it did (or why not) and
/// reads the ledger again. True when the write went through.
Future<bool> runMoneyWrite(
  BuildContext context,
  Future<String> Function() write, {
  Future<void> Function()? undo,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final said = await write();
    messenger
      ?..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(said),
          persist: false,
          action: undo == null
              ? null
              : SnackBarAction(
                  key: const Key('money-undo'),
                  label: 'Cofnij',
                  onPressed: () async {
                    try {
                      await undo();
                    } on Object catch (e) {
                      messenger.showSnackBar(
                        SnackBar(content: Text('Nie cofnięto: $e')),
                      );
                    }
                    moneyChangedBy(container.invalidate);
                  },
                ),
        ),
      );
    return true;
  } on Object catch (e) {
    messenger
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    return false;
  } finally {
    moneyChangedBy(container.invalidate);
  }
}

/// Asks before a movement is removed.
Future<bool> confirmRemove(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Usunąć $what?'),
      content: const Text(
        'Ruch zniknie z budżetu; jego powiadomienie nie zostanie '
        'przeczytane ponownie.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Nie'),
        ),
        FilledButton(
          key: const Key('money-remove-confirm'),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Usuń'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Asks for an amount: (true, the amount), (true, null) for an empty field
/// when [allowEmpty], null when cancelled.
Future<(bool, double?)?> askAmount(
  BuildContext context, {
  required String title,
  required String label,
  String? helper,
  double? initial,
  bool allowEmpty = false,
  String fieldKey = 'amount-field',
  String saveKey = 'amount-save',
}) => showDialog<(bool, double?)>(
  context: context,
  builder: (c) => _AmountDialog(
    title: title,
    label: label,
    helper: helper,
    initial: initial,
    allowEmpty: allowEmpty,
    fieldKey: fieldKey,
    saveKey: saveKey,
  ),
);

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({
    required this.title,
    required this.label,
    required this.helper,
    required this.initial,
    required this.allowEmpty,
    required this.fieldKey,
    required this.saveKey,
  });

  final String title;
  final String label;
  final String? helper;
  final double? initial;
  final bool allowEmpty;
  final String fieldKey;
  final String saveKey;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _field = TextEditingController(text: amountField(widget.initial));
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _submit() {
    final t = _field.text.trim();
    if (t.isEmpty && widget.allowEmpty) {
      Navigator.pop(context, (true, null));
      return;
    }
    final v = parseAmount(t);
    if (v == null) {
      setState(() => _error = 'Wpisz kwotę większą od zera.');
      return;
    }
    Navigator.pop(context, (true, v));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 320,
      child: TextField(
        key: Key(widget.fieldKey),
        controller: _field,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.helper,
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Anuluj'),
      ),
      FilledButton(
        key: Key(widget.saveKey),
        onPressed: _submit,
        child: const Text('Zapisz'),
      ),
    ],
  );
}
