import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/field_limits.dart';
import 'package:pa_core/features/money/domain/money.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/features/money/presentation/money_providers.dart';
import 'package:voice_agent/features/money/presentation/money_screen.dart';
import 'package:voice_agent/features/money/presentation/money_words.dart';

/// One movement to settle (`/money/:id`), or a new one typed by hand
/// (`/money/new`, [id] null).
class MovementScreen extends ConsumerStatefulWidget {
  const MovementScreen({super.key, this.id});

  final int? id;

  @override
  ConsumerState<MovementScreen> createState() => _MovementScreenState();
}

class _MovementScreenState extends ConsumerState<MovementScreen> {
  /// As first read: the list read again behind the form must not take it, or
  /// what was typed, away.
  MoneyView? _view;
  MoneyMovement? _movement;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(moneyProvider);
    if (_view == null && state.valueOrNull != null) {
      _view = state.value;
      _movement = _view!.movement(widget.id);
    }
    final view = _view;
    final gone = view != null && widget.id != null && _movement == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.id == null ? 'Nowy ruch' : 'Doprecyzuj ruch'),
      ),
      body: view == null
          ? Center(
              child: state.hasError
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(errorText(state.error!)),
                    )
                  : const CircularProgressIndicator(),
            )
          : gone
          ? const Center(child: Text('Ten ruch jest już doprecyzowany.'))
          : _MovementForm(view: view, movement: _movement),
    );
  }
}

class _MovementForm extends ConsumerStatefulWidget {
  const _MovementForm({required this.view, this.movement});

  final MoneyView view;
  final MoneyMovement? movement;

  @override
  ConsumerState<_MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends ConsumerState<_MovementForm> {
  late final MoneyMovement? _m = widget.movement;
  late String? _kind = _m == null
      ? 'expense'
      : (movementKinds.contains(_m.kind) ? _m.kind : null);
  late int? _account = _m == null ? _defaultAccount() : _m.accountId;
  late int? _toAccount = _m?.toAccountId;
  late int? _category = _known(_m?.categoryOrSuggested);
  late DateTime _day = DateTime.now();
  late final _amount = TextEditingController(text: amountField(_m?.amount));
  late final _who = TextEditingController(text: _m?.counterparty ?? '');
  late final _note = TextEditingController(text: _m?.note ?? '');
  bool _remember = false;
  bool _rememberAccount = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _who.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Cash is what is typed by hand on the phone; cards come by themselves.
  int? _defaultAccount() {
    final open = [
      for (final a in widget.view.accounts)
        if (!a.archived && a.own) a,
    ];
    for (final a in open) {
      if (a.kind == 'cash') return a.id;
    }
    for (final a in open) {
      if (a.primary) return a.id;
    }
    return open.isEmpty ? null : open.first.id;
  }

  List<MoneyCategory> get _categories => [
    for (final c in widget.view.categories)
      if (c.kind == (_kind == 'income' ? 'income' : 'expense') &&
          (!c.archived || c.id == _m?.categoryId))
        c,
  ];

  /// [id] when the list of the kind has it: a category of the other kind does
  /// not carry over.
  int? _known(int? id) => _categories.any((c) => c.id == id) ? id : null;

  void _setKind(String kind) => setState(() {
    final was = _kind;
    _kind = kind;
    _error = null;
    // What came in, came into the transfer's other side.
    if (_m?.kind == 'income' && kind != was) {
      if (kind == 'transfer' && _toAccount == null) {
        _toAccount = _account;
        _account = null;
      } else if (was == 'transfer' && _toAccount != null) {
        _account = _toAccount;
        _toAccount = null;
      }
    }
    final kept = _known(_category);
    if (kept != _category) _remember = false;
    _category = kept;
  });

  /// Whom a remembered category is for; null when there is nothing to tell
  /// the next one by.
  String? get _rememberFor {
    final who = _who.text.trim();
    if (who.isNotEmpty) return 'dla „$who”';
    final place = _m?.suggestion?.place ?? '';
    return place.isEmpty ? null : 'dla miejsca „$place”';
  }

  /// What the picked account would learn from the notification: a card, a
  /// name; empty when nothing.
  String get _taught {
    final transfer = _kind == 'transfer';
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

  /// Runs a write; the page closes with what was done, or stays with why not.
  Future<void> _write(
    Future<String> Function(MoneyRepository repo) write, {
    Future<void> Function(MoneyRepository repo)? undo,
  }) async {
    if (_busy) return;
    final repo = ref.read(moneyRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final said = await write(repo);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(said),
            persist: false,
            action: undo == null
                ? null
                : SnackBarAction(
                    label: 'Cofnij',
                    onPressed: () async {
                      try {
                        await undo(repo);
                      } on Object catch (e) {
                        messenger.showSnackBar(
                          SnackBar(content: Text('Nie cofnięto: $e')),
                        );
                      }
                      container.invalidate(moneyProvider);
                    },
                  ),
          ),
        );
      container.invalidate(moneyProvider);
      if (mounted) navigator.pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Nie zapisano: $e';
        });
      }
    }
  }

  Future<void> _save() async {
    final kind = _kind;
    if (kind == null) {
      setState(() => _error = 'Wybierz rodzaj ruchu.');
      return;
    }
    final amount = parseAmount(_amount.text);
    if (amount == null) {
      setState(() => _error = 'Wpisz kwotę większą od zera.');
      return;
    }
    final transfer = kind == 'transfer';
    if (transfer && _account != null && _account == _toAccount) {
      setState(() => _error = 'Wybierz dwa różne konta.');
      return;
    }
    final m = _m;
    final now = DateTime.now();
    final edit = MovementEdit(
      at: m != null
          ? null
          : DateUtils.isSameDay(_day, now)
          ? now
          : DateTime(_day.year, _day.month, _day.day, 12),
      // Said only when changed: the field shows two places.
      amount: m != null && _amount.text == amountField(m.amount)
          ? null
          : amount,
      kind: kind,
      accountId: _account,
      toAccountId: transfer ? _toAccount : null,
      categoryId: transfer ? null : _category,
      counterparty: _who.text.trim(),
      note: _note.text.trim(),
      remember: _remember && !transfer && _category != null,
      rememberAccount: _taught.isNotEmpty && _rememberAccount,
    );
    if (m == null) {
      late MoneyMovement made;
      await _write((repo) async {
        made = await repo.add(edit);
        return 'Dodany: ${movementAmount(made)}';
      }, undo: (repo) => repo.remove(made.id));
    } else {
      await _write((repo) async {
        final saved = await repo.correct(m, edit);
        return 'Zapisane: ${movementAmount(saved)}';
      });
    }
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(now.year - 1, now.month),
      lastDate: now,
    );
    if (d != null && mounted) setState(() => _day = d);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = _m;
    final transfer = _kind == 'transfer';
    final taught = _taught;
    final rememberFor = _rememberFor;
    return ListView(
      key: const Key('movement-form'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (m != null) ..._what(theme, m),
        SegmentedButton<String>(
          key: const Key('movement-kind'),
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [
            for (final k in movementKinds)
              ButtonSegment(value: k, label: Text(kindLabel(k))),
          ],
          selected: {?_kind},
          onSelectionChanged: (s) {
            if (s.isNotEmpty) _setKind(s.first);
          },
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('movement-amount'),
          controller: _amount,
          autofocus: m == null,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'Kwota (${m == null || m.currency == 'PLN' || m.currency.isEmpty ? 'zł' : m.currency})',
          ),
        ),
        if (m == null)
          ListTile(
            key: const Key('movement-day'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: Text(
              DateUtils.isSameDay(_day, DateTime.now())
                  ? 'Dziś'
                  : dayKey(_day),
            ),
            onTap: _pickDay,
          ),
        const SizedBox(height: 12),
        _accountField(
          'movement-account',
          _kind == 'income' ? 'Na konto' : 'Z konta',
          _account,
          (v) => _account = v,
        ),
        const SizedBox(height: 12),
        if (transfer)
          _accountField(
            'movement-to-account',
            'Konto docelowe',
            _toAccount,
            (v) => _toAccount = v,
          )
        else
          DropdownButtonFormField<int?>(
            // A new list of the other kind starts from its own value.
            key: ValueKey('movement-category-${_kind == 'income'}'),
            initialValue: _category,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Kategoria',
              helperText:
                  _category != null &&
                      m?.categoryId == null &&
                      _category == m?.suggestion?.categoryId &&
                      (m?.suggestion?.place ?? '').isNotEmpty
                  ? 'Podpowiedź z miejsca: ${m!.suggestion!.place}'
                  : null,
            ),
            items: [
              const DropdownMenuItem(child: Text('— bez kategorii —')),
              for (final c in _categories)
                DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() {
              _category = v;
              if (v == null) _remember = false;
            }),
          ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('movement-counterparty'),
          controller: _who,
          inputFormatters: [
            LengthLimitingTextInputFormatter(PaLimits.movementCounterparty),
          ],
          decoration: const InputDecoration(labelText: 'Kontrahent'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('movement-note'),
          controller: _note,
          inputFormatters: [
            LengthLimitingTextInputFormatter(PaLimits.movementNote),
          ],
          decoration: const InputDecoration(labelText: 'Notatka'),
        ),
        if (!transfer && _category != null && rememberFor != null)
          CheckboxListTile(
            key: const Key('movement-remember'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _remember,
            onChanged: (v) => setState(() => _remember = v ?? false),
            title: Text('Zapamiętaj kategorię $rememberFor'),
          ),
        if (taught.isNotEmpty)
          CheckboxListTile(
            key: const Key('movement-remember-account'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _rememberAccount,
            onChanged: (v) => setState(() => _rememberAccount = v ?? false),
            title: Text('Zapamiętaj $taught przy tym koncie'),
          ),
        if (_error case final e?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              e,
              key: const Key('movement-error'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('movement-save'),
          onPressed: _busy ? null : _save,
          child: Text(m == null ? 'Dodaj' : 'Zapisz'),
        ),
        if (m != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('movement-duplicate'),
            onPressed: _busy
                ? null
                : () => _write((repo) async {
                    await repo.correct(m, const MovementEdit(duplicate: true));
                    return 'Odłożone jako duplikat: ${movementAmount(m)}';
                  }),
            child: const Text('To duplikat'),
          ),
        ],
      ],
    );
  }

  /// What the notification said, what is open, and the offer to join the two
  /// halves of an own transfer.
  List<Widget> _what(ThemeData theme, MoneyMovement m) {
    final other = widget.view.movement(m.pair);
    final otherAccount = widget.view.account(other?.accountId)?.name;
    return [
      Text(
        [movementAmount(m), dayTime(m.at)].join(' · '),
        style: theme.textTheme.titleMedium,
      ),
      if (m.raw.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            m.raw,
            key: const Key('movement-raw'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      if (m.pair case final pair?)
        GlassCard(
          margin: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                other == null
                    ? 'To może być przelew własny; druga połowa jest na innym '
                          'koncie.'
                    : 'To może być przelew własny: druga połowa to '
                          '${movementAmount(other)}, ${dayTime(other.at)}'
                          '${otherAccount == null ? '' : ', $otherAccount'}.',
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const Key('movement-join'),
                onPressed: _busy ? null : () => _join(m, pair),
                icon: const Icon(Icons.link),
                label: const Text('Połącz'),
              ),
            ],
          ),
        ),
      if (m.clarify.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Do ustalenia: ${m.clarify.map(clarifyLabel).join(', ')}'),
        ),
      const SizedBox(height: 16),
    ];
  }

  Future<void> _join(MoneyMovement m, int pair) async {
    late MoneyMovement made;
    await _write((repo) async {
      made = await repo.join(m.id, pair);
      return 'Przelew własny: ${movementAmount(made)}';
    }, undo: (repo) => repo.split(made.id));
  }

  Widget _accountField(
    String key,
    String label,
    int? value,
    void Function(int?) pick,
  ) => DropdownButtonFormField<int?>(
    // Another value set by a change of kind starts the field anew.
    key: ValueKey('$key-$value'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      const DropdownMenuItem(child: Text('— nie wiem —')),
      for (final a in widget.view.accounts)
        if (!a.archived || a.id == value)
          DropdownMenuItem(value: a.id, child: Text(a.name)),
    ],
    onChanged: (v) => setState(() => pick(v)),
  );
}
