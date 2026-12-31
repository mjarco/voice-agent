import 'package:flutter/material.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/core/text_limit.dart';
import 'package:pa_core/core/models/field_limits.dart';
import 'package:flutter/services.dart';

/// The controls that settle a movement, or type a new one: rodzaj, konto,
/// konto docelowe of a transfer, kategoria (the suggested one picked),
/// kontrahent, notatka, zapamiętaj, and Zapisz / Duplikat / Usuń. Mouse or
/// keyboard: Tab between them, a list opens with ↓ and filters as typed,
/// Enter in a text field or ⌘↩ saves.
class MovementForm extends StatefulWidget {
  const MovementForm({
    super.key,
    this.movement,
    required this.accounts,
    required this.categories,
    required this.onSave,
    this.onDuplicate,
    this.onDelete,
    this.withAmount = false,
    this.compact = false,
    this.onDirty,
  });

  /// Null for a movement typed by hand.
  final MoneyMovement? movement;
  final List<MoneyAccount> accounts;
  final List<MoneyCategory> categories;

  /// True when the write went through.
  final Future<bool> Function(MovementEdit edit) onSave;
  final Future<bool> Function()? onDuplicate;
  final Future<bool> Function()? onDelete;

  /// The amount and the day too (Ruchy; a notification's are its own).
  final bool withAmount;

  /// One field under another, as wide as the form.
  final bool compact;

  /// Told when the form starts and stops holding something unsaved.
  final ValueChanged<bool>? onDirty;

  @override
  State<MovementForm> createState() => MovementFormState();
}

/// No category, in the category list.
const _none = -1;

class MovementFormState extends State<MovementForm> {
  late String? _kind;
  int? _account;
  int? _toAccount;
  int? _category;
  bool _remember = false;
  bool _rememberAccount = true;
  bool _busy = false;
  String? _error;
  late final TextEditingController _counterparty;
  late final TextEditingController _note;
  late final TextEditingController _amount;
  late final TextEditingController _day;

  MoneyMovement? get _m => widget.movement;

  @override
  void initState() {
    super.initState();
    final m = _m;
    _kind = m == null
        ? 'expense'
        : (movementKinds.contains(m.kind) ? m.kind : null);
    _account = m == null ? _defaultAccount() : m.accountId;
    _toAccount = m?.toAccountId;
    _category = m?.categoryOrSuggested;
    _counterparty = TextEditingController(text: m?.counterparty ?? '')
      ..addListener(_changed);
    _note = TextEditingController(text: m?.note ?? '')..addListener(_changed);
    _amount = TextEditingController(text: amountField(m?.amount))
      ..addListener(_changed);
    _day = TextEditingController(
      text: m == null || m.day.isEmpty ? dayKey(DateTime.now()) : m.day,
    )..addListener(_changed);
    _stored = _now;
  }

  /// What the form says now, and what it said when it opened or was saved.
  Object get _now => (
    _kind,
    _account,
    _toAccount,
    _category,
    _remember,
    _rememberAccount,
    _counterparty.text,
    _note.text,
    _amount.text,
    _day.text,
  );
  late Object _stored;
  bool _told = false;

  /// Whether something here is not saved.
  bool get dirty => _now != _stored;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    final now = dirty;
    if (now == _told) return;
    _told = now;
    widget.onDirty?.call(now);
  }

  final _first = FocusNode(debugLabel: 'movement counterparty');

  /// The cursor to the first text field.
  void edit() => _first.requestFocus();

  Future<bool> save() async => !_busy && await _save();

  /// Whether the form may go: nothing unsaved in it, or the owner saved it
  /// or let it go.
  Future<bool> settled() async {
    if (!dirty) return true;
    final m = _m;
    final choice = await showDialog<bool>(
      context: context,
      // The second click of a double click is no answer.
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        key: const Key('movement-unsaved'),
        title: const Text('Niezapisane zmiany'),
        content: Text(
          m == null
              ? 'Zapisać ruch?'
              : 'Zapisać zmiany ruchu ${movementAmount(m)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(),
            child: const Text('Wróć'),
          ),
          TextButton(
            key: const Key('movement-unsaved-discard'),
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Odrzuć'),
          ),
          FilledButton(
            key: const Key('movement-unsaved-save'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Zapisz'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return false;
    return choice ? save() : true;
  }

  void _changed() => setState(() {});

  int? _defaultAccount() {
    final open = widget.accounts.where((a) => !a.archived && a.own);
    for (final a in open) {
      if (a.primary) return a.id;
    }
    return open.isEmpty ? null : open.first.id;
  }

  @override
  void dispose() {
    _counterparty.dispose();
    _note.dispose();
    _amount.dispose();
    _day.dispose();
    _first.dispose();
    super.dispose();
  }

  String get _categoryKind => _kind == 'income' ? 'income' : 'expense';

  List<MoneyCategory> get _categories => [
    for (final c in widget.categories)
      if (c.kind == _categoryKind && (!c.archived || c.id == _category)) c,
  ];

  List<MoneyAccount> get _accounts => [
    for (final a in widget.accounts)
      if (!a.archived || a.id == _account || a.id == _toAccount) a,
  ];

  /// Counts the accounts' changes of side: a menu keeps the text it showed,
  /// so each change gives new menus.
  int _sides = 0;

  void _setKind(String kind) => setState(() {
    final was = _kind;
    _kind = kind;
    _error = null;
    // What came in, came into the transfer's other side; back from a
    // transfer it is on its own account again, whatever source was picked.
    if (_m?.kind == 'income' && kind != was) {
      if (kind == 'transfer' && _toAccount == null) {
        _toAccount = _account;
        _account = null;
        _sides++;
      } else if (was == 'transfer' && _toAccount != null) {
        _account = _toAccount;
        _toAccount = null;
        _sides++;
      }
    }
    // A category of the other kind does not carry over.
    if (_category != null && !_categories.any((c) => c.id == _category)) {
      _category = null;
    }
  });

  String? get _rememberFor {
    final cp = _counterparty.text.trim();
    if (cp.isNotEmpty) return 'dla „$cp”';
    final place = _m?.suggestion?.place ?? '';
    if (place.isNotEmpty) return 'dla miejsca „$place”';
    return null;
  }

  /// "kartę ••1234", "nazwę „Konto”": what the account picked would learn;
  /// empty when nothing.
  String get _taught {
    final transfer = _kind == 'transfer';
    // The account the notification spoke of.
    final side = transfer && _m?.kind == 'income' ? _toAccount : _account;
    return [
      for (final c in _m?.clarify ?? const <String>[])
        if (c.startsWith('unknown_card:') && side != null)
          'kartę ••${c.substring(13)}'
        else if (c.startsWith('unknown_account:') && side != null ||
            c.startsWith('unknown_to_account:') &&
                transfer &&
                _toAccount != null)
          'nazwę „${c.substring(c.indexOf(':') + 1)}”',
    ].join(' i ');
  }

  Future<bool> _save() async {
    final kind = _kind;
    if (kind == null) {
      setState(() => _error = 'Wybierz rodzaj ruchu.');
      return false;
    }
    double? amount;
    DateTime? at;
    if (widget.withAmount) {
      amount = parseAmount(_amount.text);
      if (amount == null) {
        setState(() => _error = 'Wpisz kwotę większą od zera.');
        return false;
      }
      final text = _day.text.trim();
      final d = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)
          ? DateTime.tryParse(text)
          : null;
      if (d == null) {
        setState(() => _error = 'Dzień w postaci RRRR-MM-DD.');
        return false;
      }
      final m = _m;
      final now = DateTime.now();
      if (m == null) {
        at = dayKey(d) == dayKey(now)
            ? now
            : DateTime(d.year, d.month, d.day, 12);
        if (at.isAfter(now)) {
          setState(() => _error = 'Ten dzień jeszcze nie nadszedł.');
          return false;
        }
      } else {
        final was = m.at.toLocal();
        if (dayKey(d) != m.day) {
          at = DateTime(d.year, d.month, d.day, was.hour, was.minute);
        }
        if (amount == m.amount) amount = null;
      }
    }
    final transfer = kind == 'transfer';
    final edit = MovementEdit(
      at: at,
      amount: amount,
      kind: kind,
      accountId: _account,
      toAccountId: transfer ? _toAccount : null,
      categoryId: transfer ? null : _category,
      counterparty: _counterparty.text.trim(),
      note: _note.text.trim(),
      remember: _remember && !transfer && _category != null,
      rememberAccount: _taught.isNotEmpty && _rememberAccount,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.onSave(edit);
    if (mounted) {
      setState(() {
        _busy = false;
        if (ok) _stored = _now;
      });
    }
    return ok;
  }

  Future<void> _run(Future<bool> Function() action) async {
    setState(() => _busy = true);
    await action();
    if (mounted) setState(() => _busy = false);
  }

  /// Never wider than a narrow panel.
  Widget _shrunk(Widget child) => widget.compact
      ? Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(fit: BoxFit.scaleDown, child: child),
        )
      : child;

  List<Widget> _fields({
    required ThemeData theme,
    required InputDecoration Function(String label, {String? hint}) deco,
    required Widget Function(double width, Widget field) sized,
    required Widget Function({
      required String key,
      required String label,
      required int? value,
      required void Function(int?) onPick,
    })
    accountMenu,
    required List<MoneyCategory> categories,
    required int? suggested,
  }) {
    final id = _m?.id ?? 0;
    final transfer = _kind == 'transfer';
    final compact = widget.compact;
    final amountAndDay = [
      sized(
        130,
        TextField(
          key: Key('movement-amount-$id'),
          controller: _amount,
          decoration: deco('Kwota (zł)'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: (_) => _save(),
        ),
      ),
      sized(
        140,
        TextField(
          key: Key('movement-day-$id'),
          controller: _day,
          decoration: deco('Dzień', hint: 'RRRR-MM-DD'),
          onSubmitted: (_) => _save(),
        ),
      ),
    ];
    return [
      _shrunk(
        SegmentedButton<String>(
          key: Key('movement-kind-$id'),
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: [
            for (final k in movementKinds)
              ButtonSegment(value: k, label: Text(kindLabel(k))),
          ],
          selected: {?_kind},
          onSelectionChanged: (sel) {
            if (sel.isNotEmpty) _setKind(sel.first);
          },
        ),
      ),
      if (widget.withAmount)
        if (compact)
          Row(
            children: [
              Expanded(child: amountAndDay[0]),
              const SizedBox(width: 10),
              Expanded(child: amountAndDay[1]),
            ],
          )
        else
          ...amountAndDay,
      accountMenu(
        key: 'account',
        label: _kind == 'income' ? 'Na konto' : 'Z konta',
        value: _account,
        onPick: (v) => _account = v,
      ),
      if (transfer)
        accountMenu(
          key: 'to-account',
          label: 'Konto docelowe',
          value: _toAccount,
          onPick: (v) => _toAccount = v,
        )
      else
        DropdownMenu<int>(
          key: Key('movement-category-$id-$_categoryKind'),
          width: compact ? null : 240,
          expandedInsets: compact ? EdgeInsets.zero : null,
          label: const Text('Kategoria'),
          requestFocusOnTap: true,
          enableFilter: true,
          initialSelection: _category ?? _none,
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
          dropdownMenuEntries: [
            const DropdownMenuEntry(value: _none, label: '— bez kategorii —'),
            for (final c in categories)
              DropdownMenuEntry(
                value: c.id,
                label: c.name,
                trailingIcon: c.id == suggested
                    ? const Icon(Icons.place_outlined, size: 16)
                    : null,
              ),
          ],
          onSelected: (v) =>
              setState(() => _category = v == null || v == _none ? null : v),
        ),
      sized(
        220,
        TextField(
          focusNode: _first,
          key: Key('movement-counterparty-$id'),
          controller: _counterparty,
          maxLength: PaLimits.movementCounterparty,
          maxLengthEnforcement: MaxLengthEnforcement.none,
          inputFormatters: [RuneLimit(PaLimits.movementCounterparty)],
          buildCounter: nearLimitCounter,
          decoration: deco('Kontrahent'),
          onSubmitted: (_) => _save(),
        ),
      ),
      sized(
        260,
        TextField(
          key: Key('movement-note-$id'),
          controller: _note,
          maxLength: PaLimits.movementNote,
          maxLengthEnforcement: MaxLengthEnforcement.none,
          inputFormatters: [RuneLimit(PaLimits.movementNote)],
          buildCounter: nearLimitCounter,
          decoration: deco('Notatka'),
          onSubmitted: (_) => _save(),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = _m;
    final id = m?.id ?? 0;
    final transfer = _kind == 'transfer';
    final s = m?.suggestion;
    final suggested = s?.categoryId;
    String? categoryName(int? id) {
      for (final c in widget.categories) {
        if (c.id == id) return c.name;
      }
      return null;
    }

    // As tall as the lists beside them.
    InputDecoration deco(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
    );

    Widget accountMenu({
      required String key,
      required String label,
      required int? value,
      required void Function(int?) onPick,
    }) => KeyedSubtree(
      key: ValueKey('$key-$_sides'),
      child: DropdownMenu<int>(
        key: Key('movement-$key-$id'),
        width: widget.compact ? null : 240,
        expandedInsets: widget.compact ? EdgeInsets.zero : null,
        label: Text(label),
        requestFocusOnTap: true,
        enableFilter: true,
        initialSelection: value,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        dropdownMenuEntries: [
          for (final a in _accounts)
            DropdownMenuEntry(
              value: a.id,
              label: a.name,
              labelWidget: Text(
                '${a.name} · ${bankLabel(a.bank)}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onSelected: (v) => setState(() => onPick(v)),
      ),
    );

    final categories = _categories;
    final compact = widget.compact;
    Widget sized(double width, Widget field) =>
        compact ? field : SizedBox(width: width, child: field);
    final fields = _fields(
      theme: theme,
      deco: deco,
      sized: sized,
      accountMenu: accountMenu,
      categories: categories,
      suggested: suggested,
    );
    final remember = transfer
        ? null
        : CheckboxListTile(
            key: Key('movement-remember-$id'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _remember,
            onChanged: _category == null || _rememberFor == null
                ? null
                : (v) => setState(() => _remember = v ?? false),
            title: Text(
              _rememberFor == null
                  ? 'Zapamiętaj kategorię (wpisz kontrahenta)'
                  : 'Zapamiętaj kategorię ${_rememberFor!}',
              style: theme.textTheme.bodySmall,
            ),
          );
    final error = _error == null
        ? null
        : Text(
            _error!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          );
    final buttons = [
      if (widget.onDelete != null)
        TextButton(
          key: Key('movement-delete-$id'),
          onPressed: _busy ? null : () => _run(widget.onDelete!),
          child: const Text('Usuń'),
        ),
      if (widget.onDuplicate != null)
        OutlinedButton(
          key: Key('movement-duplicate-$id'),
          onPressed: _busy ? null : () => _run(widget.onDuplicate!),
          child: const Text('Duplikat'),
        ),
      FilledButton(
        key: Key('movement-save-$id'),
        onPressed: _busy ? null : _save,
        child: Text(m == null ? 'Dodaj' : 'Zapisz'),
      ),
    ];
    return SubmitScope(
      onSubmit: _busy ? null : _save,
      child: FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact)
              for (final f in fields)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: f)
            else
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: fields,
              ),
            if (s != null && (s.place.isNotEmpty || suggested != null))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.place_outlined,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        [
                          if (s.place.isNotEmpty) 'Telefon był w: ${s.place}',
                          if (categoryName(suggested) case final n?)
                            'podpowiedź: $n (${whyLabel(s.why)})',
                        ].join(' · '),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            if (_taught.isNotEmpty)
              CheckboxListTile(
                key: Key('movement-remember-account-$id'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _rememberAccount,
                onChanged: (v) => setState(() => _rememberAccount = v ?? false),
                title: Text(
                  'Zapamiętaj $_taught przy wybranym koncie',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 6),
            if (compact) ...[
              ?remember,
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: error,
                ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: buttons.reversed.toList(),
              ),
            ] else
              Row(
                children: [
                  if (remember != null)
                    Flexible(child: remember)
                  else
                    const Spacer(),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: error,
                    ),
                  for (final (i, b) in buttons.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    b,
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
