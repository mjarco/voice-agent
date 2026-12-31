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

typedef _Fields = ({
  String? kind,
  int? account,
  int? toAccount,
  int? category,
  bool remember,
  bool rememberAccount,
  String counterparty,
  String note,
  String amount,
  String day,
});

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
    final f = _stored = _fieldsOf(_m);
    _kind = f.kind;
    _account = f.account;
    _toAccount = f.toAccount;
    _category = f.category;
    _counterparty = TextEditingController(text: f.counterparty)
      ..addListener(_changed);
    _note = TextEditingController(text: f.note)..addListener(_changed);
    _amount = TextEditingController(text: f.amount)..addListener(_changed);
    _day = TextEditingController(text: f.day)..addListener(_changed);
  }

  /// The movement read again: a field the owner left alone says what the
  /// movement says now, one they changed keeps their words. Zapisz sends the
  /// whole form, so an old value left here would undo the newer one.
  @override
  void didUpdateWidget(MovementForm old) {
    super.didUpdateWidget(old);
    final m = _m;
    if (m == null || identical(m, old.movement)) return;
    final was = _stored;
    final now = _now;
    final to = _fieldsOf(m);
    // Ticks are the owner's, and Zapisz has saved them or not.
    _stored = (
      kind: to.kind,
      account: to.account,
      toAccount: to.toAccount,
      category: to.category,
      remember: was.remember,
      rememberAccount: was.rememberAccount,
      counterparty: to.counterparty,
      note: to.note,
      amount: to.amount,
      day: to.day,
    );
    _reading = true;
    if (now.kind == was.kind) _kind = to.kind;
    if (now.account == was.account) _account = to.account;
    if (now.toAccount == was.toAccount) _toAccount = to.toAccount;
    if (now.category == was.category) _category = to.category;
    if (_category != null && !_categories.any((c) => c.id == _category)) {
      _category = null;
    }
    void text(TextEditingController field, String was, String to) {
      if (field.text == was && was != to) field.text = to;
    }

    text(_counterparty, was.counterparty, to.counterparty);
    text(_note, was.note, to.note);
    text(_amount, was.amount, to.amount);
    text(_day, was.day, to.day);
    _reading = false;
    // The rule was ticked for the category that stood here.
    if (_category != now.category) _remember = false;
    if ((_account, _toAccount, _category) !=
        (now.account, now.toAccount, now.category)) {
      _sides++;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tell();
    });
  }

  /// The fields are being filled from a reading, not typed in.
  bool _reading = false;

  /// What the form says of [m] before anything is changed.
  _Fields _fieldsOf(MoneyMovement? m) => (
    kind: m == null
        ? 'expense'
        : (movementKinds.contains(m.kind) ? m.kind : null),
    account: m == null ? _defaultAccount() : m.accountId,
    toAccount: m?.toAccountId,
    category: m?.categoryOrSuggested,
    remember: false,
    rememberAccount: true,
    counterparty: m?.counterparty ?? '',
    note: m?.note ?? '',
    amount: amountField(m?.amount),
    day: m == null || m.day.isEmpty ? dayKey(DateTime.now()) : m.day,
  );

  /// What the form says now, and what the movement says.
  _Fields get _now => (
    kind: _kind,
    account: _account,
    toAccount: _toAccount,
    category: _category,
    remember: _remember,
    rememberAccount: _rememberAccount,
    counterparty: _counterparty.text,
    note: _note.text,
    amount: _amount.text,
    day: _day.text,
  );
  late _Fields _stored;
  bool _told = false;

  /// Whether something here is not saved.
  bool get dirty => _now != _stored;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _tell();
  }

  void _tell() {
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

  void _changed() {
    if (!_reading) setState(() {});
  }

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
    final sent = _now;
    final ok = await widget.onSave(edit);
    if (mounted) {
      setState(() {
        _busy = false;
        // What was typed since is not saved.
        if (ok) _stored = sent;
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
        KeyedSubtree(
          key: ValueKey('category-$_sides'),
          child: DropdownMenu<int>(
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
              // With larger text or a long error, more than one line.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (remember != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: remember,
                    )
                  else
                    const SizedBox.shrink(),
                  ?error,
                  Wrap(spacing: 8, runSpacing: 6, children: buttons),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
