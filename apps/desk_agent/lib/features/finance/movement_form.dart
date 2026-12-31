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

  @override
  State<MovementForm> createState() => _MovementFormState();
}

/// No category, in the category list.
const _none = -1;

class _MovementFormState extends State<MovementForm> {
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
    _note = TextEditingController(text: m?.note ?? '');
    _amount = TextEditingController(text: amountField(m?.amount));
    _day = TextEditingController(
      text: m == null || m.day.isEmpty ? dayKey(DateTime.now()) : m.day,
    );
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

  Future<void> _save() async {
    final kind = _kind;
    if (kind == null) {
      setState(() => _error = 'Wybierz rodzaj ruchu.');
      return;
    }
    double? amount;
    DateTime? at;
    if (widget.withAmount) {
      amount = parseAmount(_amount.text);
      if (amount == null) {
        setState(() => _error = 'Wpisz kwotę większą od zera.');
        return;
      }
      final text = _day.text.trim();
      final d = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)
          ? DateTime.tryParse(text)
          : null;
      if (d == null) {
        setState(() => _error = 'Dzień w postaci RRRR-MM-DD.');
        return;
      }
      final m = _m;
      final now = DateTime.now();
      if (m == null) {
        at = dayKey(d) == dayKey(now)
            ? now
            : DateTime(d.year, d.month, d.day, 12);
        if (at.isAfter(now)) {
          setState(() => _error = 'Ten dzień jeszcze nie nadszedł.');
          return;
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
    await widget.onSave(edit);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _run(Future<bool> Function() action) async {
    setState(() => _busy = true);
    await action();
    if (mounted) setState(() => _busy = false);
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
        width: 240,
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
    return SubmitScope(
      onSubmit: _busy ? null : _save,
      child: FocusTraversalGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<String>(
                  key: Key('movement-kind-$id'),
                  showSelectedIcon: false,
                  emptySelectionAllowed: true,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: [
                    for (final k in movementKinds)
                      ButtonSegment(value: k, label: Text(kindLabel(k))),
                  ],
                  selected: {?_kind},
                  onSelectionChanged: (sel) {
                    if (sel.isNotEmpty) _setKind(sel.first);
                  },
                ),
                if (widget.withAmount) ...[
                  SizedBox(
                    width: 130,
                    child: TextField(
                      key: Key('movement-amount-$id'),
                      controller: _amount,
                      decoration: deco('Kwota (zł)'),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: TextField(
                      key: Key('movement-day-$id'),
                      controller: _day,
                      decoration: deco('Dzień', hint: 'RRRR-MM-DD'),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                ],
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
                    width: 240,
                    label: const Text('Kategoria'),
                    requestFocusOnTap: true,
                    enableFilter: true,
                    initialSelection: _category ?? _none,
                    inputDecorationTheme: const InputDecorationTheme(
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      const DropdownMenuEntry(
                        value: _none,
                        label: '— bez kategorii —',
                      ),
                      for (final c in categories)
                        DropdownMenuEntry(
                          value: c.id,
                          label: c.name,
                          trailingIcon: c.id == suggested
                              ? const Icon(Icons.place_outlined, size: 16)
                              : null,
                        ),
                    ],
                    onSelected: (v) => setState(
                      () => _category = v == null || v == _none ? null : v,
                    ),
                  ),
                SizedBox(
                  width: 220,
                  child: TextField(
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
                SizedBox(
                  width: 260,
                  child: TextField(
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
              ],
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
            Row(
              children: [
                if (!transfer)
                  Flexible(
                    child: CheckboxListTile(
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
                    ),
                  )
                else
                  const Spacer(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                if (widget.onDelete != null)
                  TextButton(
                    key: Key('movement-delete-$id'),
                    onPressed: _busy ? null : () => _run(widget.onDelete!),
                    child: const Text('Usuń'),
                  ),
                if (widget.onDuplicate != null) ...[
                  const SizedBox(width: 4),
                  OutlinedButton(
                    key: Key('movement-duplicate-$id'),
                    onPressed: _busy ? null : () => _run(widget.onDuplicate!),
                    child: const Text('Duplikat'),
                  ),
                ],
                const SizedBox(width: 8),
                FilledButton(
                  key: Key('movement-save-$id'),
                  onPressed: _busy ? null : _save,
                  child: Text(m == null ? 'Dodaj' : 'Zapisz'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
