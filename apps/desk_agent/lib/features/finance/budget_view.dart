import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/finance/finance_cards.dart';
import 'package:desk_agent/features/finance/finance_chart.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';
import 'package:desk_agent/features/finance/movement_row.dart';
import 'package:desk_agent/features/finance/movements_view.dart';

/// Budżet: the month's income, expenses and surplus, the categories against
/// their plans (a plan is changed here), twelve months, the cushion, the
/// year's IKE and IKZE limits, where the surplus should go, and the
/// accounts with their balances. Accounts and categories are managed in the
/// browser.
class BudgetView extends ConsumerWidget {
  const BudgetView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(budgetProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories = ref.watch(moneyCategoriesProvider);
    final error = budget.error ?? accounts.error ?? categories.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 4),
          child: Align(alignment: Alignment.centerLeft, child: MonthSwitch()),
        ),
        Expanded(
          child: error != null
              ? SectionError(
                  message: '$error',
                  onRetry: () => moneyChangedBy(ref.invalidate),
                )
              : switch ((
                  budget.valueOrNull,
                  accounts.valueOrNull,
                  categories.valueOrNull,
                )) {
                  (final b?, final accs?, final cs?) => _Body(
                    budget: b,
                    accounts: accs,
                    categories: cs,
                  ),
                  _ => const Center(child: CircularProgressIndicator()),
                },
        ),
      ],
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.budget,
    required this.accounts,
    required this.categories,
  });

  final Budget budget;
  final List<MoneyAccount> accounts;
  final List<MoneyCategory> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final b = budget;
    final open = [
      if (b.uncategorized > 0) 'bez kategorii ${zl(b.uncategorized)}',
      if (b.unknown > 0) 'nieznany rodzaj ${zl(b.unknown)}',
    ];
    final over = [
      for (final c in b.categoriesOf('expense'))
        if (c.over) c,
    ]..sort((x, y) => (x.left ?? 0).compareTo(y.left ?? 0));
    // Its own reading: the month's numbers do not wait for it.
    final latest = ref.watch(monthMovementsProvider).valueOrNull ?? const [];
    return SignalColumns(
      name: 'budget',
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      leftFlex: 1,
      rightFlex: 1,
      top: [
        SignalTiles(
          tiles: [
            SignalTile(
              icon: Icons.south_west,
              label: 'Wpływy',
              value: zl(b.income),
              tone: b.income > 0 ? SignalTone.moved : SignalTone.none,
            ),
            SignalTile(
              icon: Icons.north_east,
              label: b.planned > 0
                  ? 'Wydatki · plan ${zl(b.planned)}'
                  : 'Wydatki',
              value: zl(b.expenses),
            ),
            SignalTile(
              icon: Icons.savings_outlined,
              label: 'Nadwyżka',
              value: signedZl(b.surplus),
              tone: b.surplus < 0 ? SignalTone.overdue : SignalTone.none,
            ),
            SignalTile(
              key: const Key('budget-over'),
              icon: Icons.warning_amber,
              label: 'Ponad plan',
              value: over.isEmpty
                  ? 'nic'
                  : '${over.first.name} ${signedZl(-(over.first.left ?? 0))}'
                        '${over.length > 1 ? ' i ${over.length - 1} więcej' : ''}',
              tone: over.isEmpty ? SignalTone.none : SignalTone.overdue,
            ),
            SignalTile(
              icon: Icons.help_outline,
              label: 'Do ustalenia',
              value: b.clarify == 0 ? 'nic' : movementsCount(b.clarify),
              tone: b.clarify == 0 ? SignalTone.none : SignalTone.waiting,
              onTap: b.clarify == 0 ? null : () => _toClarify(ref),
              action: b.clarify == 0
                  ? null
                  : IconButton(
                      key: const Key('budget-to-clarify'),
                      tooltip: 'Do doprecyzowania',
                      onPressed: () => _toClarify(ref),
                      icon: const Icon(Icons.chevron_right, size: 20),
                    ),
            ),
          ],
        ),
        if (open.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'W wydatkach: ${open.join(', ')}.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: toneColors(context, SignalTone.waiting)!.ink,
              ),
            ),
          ),
      ],
      left: [
        FinanceCard(
          title: 'Plan i wydatki',
          icon: Icons.donut_small_outlined,
          about:
              '${b.planned > 0 ? 'Plan razem ${zl(b.planned)}. ' : ''}'
              'Wydane wobec planu miesiąca; kliknij plan, żeby go zmienić '
              '(pusty: tylko śledzenie).',
          child: _Categories(
            rows: b.categoriesOf('expense'),
            categories: categories,
          ),
        ),
        if (b.categoriesOf('income').any((c) => c.spent > 0 || c.plan != null))
          FinanceCard(
            title: 'Wpływy według kategorii',
            icon: Icons.south_west,
            child: _Categories(
              rows: b.categoriesOf('income'),
              categories: categories,
            ),
          ),
        FinanceCard(
          title: 'Dwanaście miesięcy',
          icon: Icons.bar_chart,
          about:
              'Wpływy i wydatki miesiąc po miesiącu, do wybranego; '
              'najedź na miesiąc, by zobaczyć kwoty.',
          child: FinanceMonthBars(
            key: const Key('budget-months'),
            selected: parseMonth(b.month),
            months: [
              for (final m in b.months)
                if (parseMonth(m.month) case final d?)
                  MonthBar(month: d, income: m.income, expenses: m.expenses),
            ],
          ),
        ),
      ],
      right: [
        if (b.advice.isNotEmpty)
          FinanceCard(
            title: 'Co z nadwyżką',
            icon: Icons.lightbulb_outline,
            about: 'Najpierw poduszka, potem IKE i IKZE.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final a in b.advice)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          a.kind == 'deficit'
                              ? Icons.warning_amber_outlined
                              : Icons.arrow_right,
                          size: 18,
                          color: a.kind == 'deficit'
                              ? directionInk(context, -1)
                              : theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(child: Text(adviceText(a))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (latest.isNotEmpty)
          FinanceCard(
            key: const Key('budget-latest'),
            title: 'Ostatnie ruchy',
            icon: Icons.receipt_long_outlined,
            trailing: TextButton(
              onPressed: () => _toMovements(ref, null),
              child: const Text('Wszystkie'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final m in latest.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: MovementRow(
                      key: Key('budget-movement-${m.id}'),
                      movement: m,
                      names: MoneyNames(
                        accounts: accounts,
                        categories: categories,
                      ),
                      withDay: true,
                      onTap: () => _toMovements(ref, m.id),
                    ),
                  ),
              ],
            ),
          ),
        FinanceCard(
          title: 'Poduszka',
          icon: Icons.savings_outlined,
          about: 'Konto oszczędnościowe z celem.',
          child: b.cushions.isEmpty
              ? const Text(
                  'Żadne konto nie ma celu; cel ustawia się w '
                  'przeglądarce.',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final c in b.cushions) _CushionRow(cushion: c),
                  ],
                ),
        ),
        FinanceCard(
          title: 'Limity IKE i IKZE',
          icon: Icons.event_available_outlined,
          about: 'Wpłaty w tym roku według rejestru inwestycji.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (b.allowances.isEmpty) const Text('Brak limitów na ten rok.'),
              for (final a in b.allowances)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              a.account,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          Text(
                            'zostało ${zl(a.left)}',
                            key: Key('allowance-${a.account}'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      FinanceFill(pct: a.usedPct),
                      const SizedBox(height: 2),
                      Text(
                        'wpłacono ${zl(a.paidIn)} z ${zl(a.limit)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        FinanceCard(
          title: 'Konta',
          icon: Icons.account_balance_outlined,
          about:
              'Saldo wpisane i przesunięte o ruchy od tamtej chwili. '
              'Konta dodaje się i zmienia w przeglądarce.',
          child: _Accounts(accounts: accounts),
        ),
      ],
    );
  }

  static void _toClarify(WidgetRef ref) =>
      ref.read(financeViewProvider.notifier).state = FinanceView.clarify;

  /// To Ruchy, on [movement]; the filters would hide it.
  static void _toMovements(WidgetRef ref, int? movement) {
    ref.read(movementsAccountProvider.notifier).state = null;
    ref.read(movementsStateProvider.notifier).state = null;
    ref.read(movementsTransfersProvider.notifier).state = true;
    ref.read(movementAskedProvider.notifier).state = movement;
    ref.read(financeViewProvider.notifier).state = FinanceView.movements;
  }
}

class _Categories extends ConsumerWidget {
  const _Categories({required this.rows, required this.categories});

  final List<CategoryMonth> rows;
  final List<MoneyCategory> categories;

  Future<void> _editPlan(
    BuildContext context,
    WidgetRef ref,
    CategoryMonth row,
  ) async {
    MoneyCategory? category;
    for (final c in categories) {
      if (c.id == row.id) category = c;
    }
    if (category == null) return;
    final plan = await askAmount(
      context,
      title: 'Plan: ${row.name}',
      label: 'Na miesiąc (zł)',
      helper: 'Pusty: kategoria tylko śledzona.',
      initial: row.plan,
      allowEmpty: true,
      fieldKey: 'plan-field',
      saveKey: 'plan-save',
    );
    if (plan == null || !plan.$1 || !context.mounted) return;
    final repo = ref.read(moneyRepositoryProvider);
    final c = category;
    await runMoneyWrite(context, () async {
      await repo.setPlan(c, plan.$2);
      return plan.$2 == null
          ? '${row.name}: bez planu'
          : '${row.name}: plan ${zl(plan.$2!)}';
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final sorted = [...rows]
      ..sort((a, b) {
        if (a.over != b.over) return a.over ? -1 : 1;
        return b.spent.compareTo(a.spent);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in sorted)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.count > 0 ? '${c.name} (${c.count})' : c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      zl(c.spent),
                      style: TextStyle(
                        color: c.over ? directionInk(context, -1) : null,
                      ),
                    ),
                    Text(' / ', style: theme.textTheme.bodySmall),
                    TextButton(
                      key: Key('plan-${c.id}'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(0, 26),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: theme.textTheme.bodyMedium,
                      ),
                      onPressed: () => _editPlan(context, ref, c),
                      child: Text(c.plan == null ? 'ustaw' : zl(c.plan!)),
                    ),
                  ],
                ),
                if (c.plan != null)
                  Row(
                    children: [
                      Expanded(
                        child: FinanceFill(pct: c.usedPct, over: c.over),
                      ),
                      if (c.left case final left?) ...[
                        const SizedBox(width: 10),
                        Tooltip(
                          message: left < 0 ? 'ponad plan' : 'zostało',
                          child: Text(
                            signedZl(left),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: directionInk(context, left),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CushionRow extends ConsumerWidget {
  const _CushionRow({required this.cushion});

  final Cushion cushion;

  Future<void> _setBalance(BuildContext context, WidgetRef ref) async {
    final c = cushion;
    final answer = await askAmount(
      context,
      title: 'Saldo: ${c.name}',
      label: 'Saldo teraz (zł)',
      helper: 'Od niego liczą się ruchy na tym koncie.',
      initial: c.current,
      fieldKey: 'balance-field',
      saveKey: 'balance-save',
    );
    final value = answer?.$2;
    if (value == null || !context.mounted) return;
    final repo = ref.read(moneyRepositoryProvider);
    await runMoneyWrite(context, () async {
      await repo.setBalance(c.accountId, value);
      return '${c.name}: saldo ${zl(value)}';
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = cushion;
    final current = c.current;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(c.name, style: theme.textTheme.titleSmall)),
              FilledButton.tonal(
                key: Key('cushion-balance-${c.accountId}'),
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                onPressed: () => _setBalance(context, ref),
                child: Text(current == null ? 'Wpisz saldo' : 'Zmień saldo'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FinanceFill(pct: c.fillPct ?? 0),
          const SizedBox(height: 2),
          Text(
            current == null
                ? 'Cel ${zl(c.target)}; saldo nieznane.'
                : '${zl(current)} z ${zl(c.target)}'
                      '${c.fillPct == null ? '' : ' (${number(c.fillPct!, 0)} %)'}'
                      '${(c.short ?? 0) > 0 ? '; brakuje ${zl(c.short!)}' : '; pełna'}',
            key: Key('cushion-${c.accountId}'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Accounts extends StatelessWidget {
  const _Accounts({required this.accounts});

  final List<MoneyAccount> accounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    final shown = [
      for (final a in accounts)
        if (!a.archived) a,
    ];
    if (shown.isEmpty) return const Text('Brak kont.');
    return Column(
      children: [
        for (final a in shown)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    a.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    [
                      bankLabel(a.bank),
                      accountKindLabel(a.kind),
                      if (!a.own && a.kind != 'external') 'poza domem',
                      if (a.primary) 'główne',
                      if (a.target != null) 'cel ${zl(a.target!)}',
                    ].join(' · '),
                    style: style,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    a.current == null ? 'saldo nieustawione' : zl(a.current!),
                    textAlign: TextAlign.end,
                    style: style,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
