import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/finance/finance_cards.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';
import 'package:desk_agent/features/finance/movement_panel.dart';
import 'package:desk_agent/features/finance/movement_row.dart';

/// The month of Ruchy and Budżet, with ← and →.
class MonthSwitch extends ConsumerWidget {
  const MonthSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(moneyMonthProvider);
    final now = DateTime.now();
    final latest = month.year == now.year && month.month == now.month;
    void go(int by) => ref.read(moneyMonthProvider.notifier).state = DateTime(
      month.year,
      month.month + by,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: const Key('money-month-back'),
          tooltip: 'Poprzedni miesiąc',
          onPressed: () => go(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        SizedBox(
          width: 150,
          child: Text(
            monthName(month),
            key: const Key('money-month'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton(
          key: const Key('money-month-on'),
          tooltip: 'Następny miesiąc',
          onPressed: latest ? null : () => go(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

/// Opens the form of a movement, or of a new one, in a dialog.
Future<void> openMovementDialog(
  BuildContext context,
  WidgetRef ref, {
  MoneyMovement? movement,
  MoneyMovement? other,
  required List<MoneyAccount> accounts,
  required List<MoneyCategory> categories,
}) {
  // Read again while the dialog is open; the last one known when it left the
  // list.
  var current = movement;
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(
        movement == null ? 'Nowy ruch' : 'Ruch ${movementAmount(movement)}',
      ),
      content: SizedBox(
        width: 820,
        child: SingleChildScrollView(
          child: Consumer(
            builder: (_, ref, _) {
              final read = ref.watch(movementsProvider).valueOrNull;
              current =
                  read?.where((m) => m.id == movement?.id).firstOrNull ??
                  current;
              return MovementPanel(
                movement: current,
                other: other,
                accounts: accounts,
                categories: categories,
                host: context,
                onDone: () {
                  if (c.mounted) Navigator.pop(c);
                },
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Zamknij'),
        ),
      ],
    ),
  );
}

/// Ruchy: a month's movements by day with account and state filters; the one
/// under the cursor or clicked is corrected beside the list (in a dialog on
/// a narrow page), ⌘N types a new one, and the new ones with nothing open
/// are confirmed together.
class MovementsView extends ConsumerStatefulWidget {
  const MovementsView({super.key});

  @override
  ConsumerState<MovementsView> createState() => _MovementsViewState();
}

class _MovementsViewState extends ConsumerState<MovementsView>
    with MovementBeside {
  @override
  List<MoneyMovement> listed = const [];

  /// The panel keeps its form as the columns come and go.
  final _panelKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final movements = ref.watch(movementsProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories = ref.watch(moneyCategoriesProvider);
    final account = ref.watch(movementsAccountProvider);
    final state = ref.watch(movementsStateProvider);
    final as = accounts.valueOrNull ?? const <MoneyAccount>[];
    final cs = categories.valueOrNull ?? const <MoneyCategory>[];
    final transfers = ref.watch(movementsTransfersProvider);
    final ms = [
      for (final m in movements.valueOrNull ?? const <MoneyMovement>[])
        if (transfers || (m.kind != 'transfer' && m.joinedTo == null)) m,
    ];
    listed = ms;
    refreshShown();
    final ready = accounts.hasValue && categories.hasValue;
    final confirmable = confirmableIds(ms);
    final repo = ref.read(moneyRepositoryProvider);

    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const MonthSwitch(),
          DropdownMenu<int>(
            key: const Key('movements-account'),
            width: 230,
            label: const Text('Konto'),
            initialSelection: account ?? -1,
            requestFocusOnTap: true,
            enableFilter: true,
            inputDecorationTheme: const InputDecorationTheme(
              isDense: true,
              border: OutlineInputBorder(),
            ),
            dropdownMenuEntries: [
              const DropdownMenuEntry(value: -1, label: 'Wszystkie konta'),
              for (final a in as) DropdownMenuEntry(value: a.id, label: a.name),
            ],
            onSelected: (v) =>
                ref.read(movementsAccountProvider.notifier).state =
                    v == null || v < 0 ? null : v,
          ),
          SegmentedButton<String>(
            key: const Key('movements-state'),
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: '', label: Text('Wszystkie')),
              ButtonSegment(value: 'new', label: Text('Nowe')),
              ButtonSegment(value: 'confirmed', label: Text('Potwierdzone')),
              ButtonSegment(value: 'duplicate', label: Text('Duplikaty')),
            ],
            selected: {state ?? ''},
            onSelectionChanged: (s) =>
                ref.read(movementsStateProvider.notifier).state =
                    s.first.isEmpty ? null : s.first,
          ),
          FilterChip(
            key: const Key('movements-transfers'),
            label: const Text('Przelewy własne'),
            selected: transfers,
            onSelected: (v) =>
                ref.read(movementsTransfersProvider.notifier).state = v,
          ),
          FilledButton.tonal(
            key: const Key('movements-confirm'),
            onPressed: confirmable.isEmpty
                ? null
                : () => runMoneyWrite(context, () async {
                    final n = await repo.confirm(confirmable);
                    return 'Potwierdzone: ${movementsCount(n)}';
                  }),
            child: Text(
              confirmable.isEmpty
                  ? 'Nic do potwierdzenia'
                  : 'Potwierdź ${movementsCount(confirmable.length)} bez wątpliwości',
            ),
          ),
          FilledButton.icon(
            key: const Key('movements-add'),
            onPressed: !ready
                ? null
                : () => openMovementDialog(
                    context,
                    ref,
                    accounts: as,
                    categories: cs,
                  ),
            icon: const Icon(Icons.add),
            label: const Text('Dodaj ruch (⌘N)'),
          ),
        ],
      ),
    );

    final error = movements.error ?? accounts.error ?? categories.error;
    if (movements.hasValue && ready && !movements.isLoading) _askedFor(ms);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        Expanded(
          // A failed reading does not take away what is typed.
          child: error != null && !dirty
              ? SectionError(
                  message: '$error',
                  onRetry: () => moneyChangedBy(ref.invalidate),
                )
              : !movements.hasValue || !ready
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, box) => _body(
                    box,
                    ms,
                    MoneyNames(accounts: as, categories: cs),
                    transfers: transfers,
                  ),
                ),
        ),
      ],
    );
  }

  /// The movement another view asked for, chosen once its month is read.
  void _askedFor(List<MoneyMovement> ms) {
    final id = ref.read(movementAskedProvider);
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(movementAskedProvider.notifier).state = null;
      final m = ms.where((m) => m.id == id).firstOrNull;
      if (m != null && wide) choose(m);
    });
  }

  Widget _body(
    BoxConstraints box,
    List<MoneyMovement> ms,
    MoneyNames names, {
    required bool transfers,
  }) {
    wide = box.maxWidth >= SignalColumns.twoFrom;
    if (wide) {
      keptNarrow = false;
    } else if (dirty) {
      // Stays until it is closed, also when the text is as it was again.
      keptNarrow = true;
    }
    final list = ms.isEmpty
        ? Center(
            child: Text(
              transfers
                  ? 'W tym miesiącu nie ma ruchów.'
                  : 'W tym miesiącu nie ma ruchów poza przelewami '
                        'własnymi.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          )
        : _list(ms, names);
    final m = shown;
    final panel = m == null ? null : _panel(m, ms, names);
    if (!wide) return keptNarrow && panel != null ? panel : list;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: 3, child: list),
        Expanded(
          flex: 2,
          child:
              panel ??
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 48, 24, 0),
                child: Text(
                  ms.isEmpty
                      ? ''
                      : 'Wybierz ruch, kliknięciem albo ↓, żeby go zobaczyć '
                            'i poprawić.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
        ),
      ],
    );
  }

  Widget _panel(MoneyMovement m, List<MoneyMovement> ms, MoneyNames names) {
    final theme = Theme.of(context);
    final sign = m.state == 'duplicate' ? 0.0 : movementSign(m);
    return KeyedSubtree(
      key: _panelKey,
      child: beside(
        SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(wide ? 0 : 24, 8, 24, 24),
          child: SignalCard(
            key: const Key('movement-beside'),
            color: directionColor(context, sign),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      movementIcon(m),
                      size: 20,
                      color: directionColor(context, sign),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        movementTitle(m, names),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      key: const Key('movement-beside-close'),
                      tooltip: 'Zamknij',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => show(null),
                      icon: const Icon(Icons.close, size: 20),
                    ),
                  ],
                ),
                Text(
                  movementAmount(m),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: directionInk(context, sign),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                MovementPanel(
                  movement: m,
                  other: ms.where((o) => o.id == m.pair).firstOrNull,
                  accounts: names.accounts,
                  categories: names.categories,
                  host: context,
                  compact: true,
                  formKey: form,
                  onDirty: setDirty,
                  onDone: () => finished(m),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _open(MoneyMovement m, List<MoneyMovement> ms, MoneyNames names) =>
      openMovementDialog(
        context,
        ref,
        movement: m,
        other: ms.where((o) => o.id == m.pair).firstOrNull,
        accounts: names.accounts,
        categories: names.categories,
      );

  Widget _list(List<MoneyMovement> ms, MoneyNames names) {
    final repo = ref.read(moneyRepositoryProvider);
    bool counts(MoneyMovement m) =>
        m.state != 'duplicate' && m.currency == 'PLN';
    double sum(Iterable<MoneyMovement> of, String kind) => of
        .where((m) => counts(m) && m.kind == kind)
        .fold<double>(0, (s, m) => s + m.amount);
    String dayOf(MoneyMovement m) =>
        m.day.isEmpty ? dayKey(m.at.toLocal()) : m.day;
    final days = <String, List<(int, MoneyMovement)>>{};
    for (final (i, m) in ms.indexed) {
      (days[dayOf(m)] ??= []).add((i, m));
    }
    String daySum(Iterable<MoneyMovement> of) =>
        of.any((m) => counts(m) && movementSign(m) != 0)
        ? signedZl(sum(of, 'income') - sum(of, 'expense'))
        : '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 4, 16, 24),
      children: [
        Text(
          '${movementsCount(ms.length)} · wydatki ${zl(sum(ms, 'expense'))} · '
          'wpływy ${zl(sum(ms, 'income'))} (bez duplikatów i przelewów)',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        for (final MapEntry(key: day, value: rows) in days.entries) ...[
          GroupHeading(dayHeading(day), line: daySum(rows.map((r) => r.$2))),
          for (final (i, m) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: KeyRow(
                index: i,
                id: rowId(m),
                onOpen: () => wide ? edit(m) : _open(m, ms, names),
                onEdit: () => wide ? edit(m) : _open(m, ms, names),
                child: MovementRow(
                  key: Key('movement-row-${m.id}'),
                  movement: m,
                  names: names,
                  onTap: () => wide ? choose(m) : _open(m, ms, names),
                  actions: [
                    if (m.confirmable)
                      IconButton(
                        key: Key('movement-confirm-${m.id}'),
                        tooltip: 'Potwierdź',
                        onPressed: () => runMoneyWrite(context, () async {
                          await repo.confirm([m.id]);
                          return 'Potwierdzone: ${movementAmount(m)}';
                        }),
                        icon: const Icon(Icons.check),
                      ),
                    IconButton(
                      key: Key('movement-edit-${m.id}'),
                      tooltip: 'Popraw (E)',
                      onPressed: () => wide ? edit(m) : _open(m, ms, names),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
