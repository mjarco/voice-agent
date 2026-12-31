import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/finance/finance_chart.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';
import 'package:desk_agent/features/finance/movement_form.dart';
import 'package:desk_agent/features/finance/own_transfer.dart';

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
  final repo = ref.read(moneyRepositoryProvider);
  return showDialog<void>(
    context: context,
    builder: (c) {
      Future<bool> close(Future<bool> done) async {
        final ok = await done;
        if (ok && c.mounted) Navigator.pop(c);
        return ok;
      }

      final m = movement;
      return AlertDialog(
        title: Text(m == null ? 'Nowy ruch' : 'Ruch ${movementAmount(m)}'),
        content: SizedBox(
          width: 820,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m != null) ...[
                  Text(
                    [
                      dayTime(m.at),
                      stateLabel(m.state),
                      if (m.method.isNotEmpty) m.method,
                      m.source == 'manual'
                          ? 'wpisany ręcznie'
                          : 'z powiadomienia',
                    ].join(' · '),
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                  if (m.raw.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SelectableText(
                      m.raw,
                      style: Theme.of(c).textTheme.bodySmall,
                    ),
                  ],
                  if (m.clarify.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Do ustalenia: ${m.clarify.map(clarifyLabel).join(', ')}',
                      style: Theme.of(c).textTheme.bodySmall?.copyWith(
                        color: Theme.of(c).colorScheme.tertiary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                ],
                if (m?.pair != null) ...[
                  OwnTransferOffer(
                    movement: m!,
                    other: other,
                    accounts: accounts,
                    onDone: () {
                      if (c.mounted) Navigator.pop(c);
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                // A joined half is settled with its transfer.
                if (m?.joinedTo case final joined?)
                  Row(
                    children: [
                      const Expanded(child: Text('Połowa przelewu własnego.')),
                      OutlinedButton(
                        key: Key('movement-split-${m!.id}'),
                        onPressed: () => close(
                          runMoneyWrite(context, () async {
                            await repo.split(joined);
                            return 'Rozłączone: ${movementAmount(m)}';
                          }),
                        ),
                        child: const Text('Rozłącz'),
                      ),
                    ],
                  )
                else
                  MovementForm(
                    movement: m,
                    accounts: accounts,
                    categories: categories,
                    withAmount: true,
                    onSave: (edit) => close(
                      runMoneyWrite(context, () async {
                        if (m == null) {
                          final made = await repo.add(edit);
                          return 'Dodany: ${movementAmount(made)}';
                        }
                        await repo.correct(m, edit);
                        return 'Zapisane: ${movementAmount(m)}';
                      }),
                    ),
                    onDuplicate: m == null || m.state == 'duplicate'
                        ? null
                        : () => close(
                            runMoneyWrite(context, () async {
                              await repo.correct(
                                m,
                                const MovementEdit(duplicate: true),
                              );
                              return 'Odłożone jako duplikat: ${movementAmount(m)}';
                            }),
                          ),
                    onDelete: m == null
                        ? null
                        : () async {
                            if (!await confirmRemove(
                              c,
                              'ruch ${movementAmount(m)}',
                            )) {
                              return false;
                            }
                            if (!context.mounted) return false;
                            return close(
                              runMoneyWrite(context, () async {
                                await repo.remove(m.id);
                                return 'Usunięty: ${movementAmount(m)}';
                              }),
                            );
                          },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Zamknij'),
          ),
        ],
      );
    },
  );
}

/// Ruchy: a month's movements with account and state filters; a click opens
/// one to correct, ⌘N types a new one, and the new ones with nothing open
/// are confirmed together.
class MovementsView extends ConsumerWidget {
  const MovementsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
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
    final ready = accounts.hasValue && categories.hasValue;
    final confirmable = confirmableIds(ms);
    final repo = ref.read(moneyRepositoryProvider);

    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 24, 8),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        const Divider(height: 1),
        Expanded(
          child: error != null
              ? SectionError(
                  message: '$error',
                  onRetry: () => moneyChangedBy(ref.invalidate),
                )
              : !movements.hasValue || !ready
              ? const Center(child: CircularProgressIndicator())
              : ms.isEmpty
              ? Center(
                  child: Text(
                    transfers
                        ? 'W tym miesiącu nie ma ruchów.'
                        : 'W tym miesiącu nie ma ruchów poza przelewami '
                              'własnymi.',
                    style: theme.textTheme.bodyLarge,
                  ),
                )
              : _List(movements: ms, accounts: as, categories: cs),
        ),
      ],
    );
  }
}

class _List extends ConsumerWidget {
  const _List({
    required this.movements,
    required this.accounts,
    required this.categories,
  });

  final List<MoneyMovement> movements;
  final List<MoneyAccount> accounts;
  final List<MoneyCategory> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final style = theme.textTheme.bodySmall;
    String account(int? id) {
      for (final a in accounts) {
        if (a.id == id) return a.name;
      }
      return id == null ? '—' : '#$id';
    }

    String category(int? id) {
      for (final c in categories) {
        if (c.id == id) return c.name;
      }
      return id == null ? '—' : '#$id';
    }

    final counted = [
      for (final m in movements)
        if (m.state != 'duplicate' && m.currency == 'PLN') m,
    ];
    final spent = counted
        .where((m) => m.kind == 'expense')
        .fold<double>(0, (s, m) => s + m.amount);
    final earned = counted
        .where((m) => m.kind == 'income')
        .fold<double>(0, (s, m) => s + m.amount);

    const flex = [3, 3, 3, 4, 3, 5, 2];
    Widget cells(List<Widget> c, {bool head = false}) => Row(
      children: [
        for (final (i, w) in c.indexed)
          Expanded(
            flex: flex[i],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: DefaultTextStyle.merge(
                style: head
                    ? const TextStyle(fontWeight: FontWeight.w600)
                    : null,
                child: Align(
                  alignment: i == 2
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: w,
                ),
              ),
            ),
          ),
      ],
    );
    Text t(String s, {Color? color, bool bold = false}) => Text(
      s,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style?.copyWith(
        color: color,
        fontWeight: bold ? FontWeight.w600 : null,
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 24, 24),
      children: [
        Text(
          '${movementsCount(movements.length)} · wydatki ${zl(spent)} · '
          'wpływy ${zl(earned)} (bez duplikatów i przelewów)',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        cells([
          t('Kiedy', bold: true),
          t('Rodzaj', bold: true),
          t('Kwota', bold: true),
          t('Konto', bold: true),
          t('Kategoria', bold: true),
          t('Kontrahent / opis', bold: true),
          t('Stan', bold: true),
        ], head: true),
        const Divider(height: 8),
        for (final m in movements)
          InkWell(
            key: Key('movement-row-${m.id}'),
            borderRadius: BorderRadius.circular(4),
            onTap: () => openMovementDialog(
              context,
              ref,
              movement: m,
              other: movements.where((o) => o.id == m.pair).firstOrNull,
              accounts: accounts,
              categories: categories,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: cells([
                t(dayTime(m.at)),
                t(kindLabel(m.kind)),
                t(
                  movementAmount(m),
                  color: switch (m.kind) {
                    'expense' => colors.down,
                    'income' => colors.up,
                    _ => null,
                  },
                ),
                t(
                  m.kind == 'transfer'
                      ? '${account(m.accountId)} → ${account(m.toAccountId)}'
                      : account(m.accountId),
                ),
                t(m.kind == 'transfer' ? '' : category(m.categoryId)),
                t(
                  [
                    if (m.counterparty.isNotEmpty) m.counterparty,
                    if (m.note.isNotEmpty) m.note,
                    if (m.counterparty.isEmpty && m.note.isEmpty) m.method,
                  ].join(' · '),
                ),
                m.clarify.isNotEmpty
                    ? Tooltip(
                        message:
                            'Do ustalenia: ${m.clarify.map(clarifyLabel).join(', ')}',
                        child: t(
                          'do ustalenia',
                          color: theme.colorScheme.tertiary,
                          bold: true,
                        ),
                      )
                    : t(
                        stateLabel(m.state),
                        color: m.state == 'duplicate'
                            ? theme.colorScheme.outline
                            : null,
                      ),
              ]),
            ),
          ),
      ],
    );
  }
}
