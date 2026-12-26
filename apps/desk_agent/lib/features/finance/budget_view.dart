import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/finance/finance_cards.dart';
import 'package:desk_agent/features/finance/finance_chart.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';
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
          padding: EdgeInsets.fromLTRB(16, 8, 24, 8),
          child: Align(alignment: Alignment.centerLeft, child: MonthSwitch()),
        ),
        const Divider(height: 1),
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
    final colors = FinanceColors.of(context);
    final b = budget;
    final month = parseMonth(b.month);
    Widget tile(String name, String value, {Color? color, String sub = ''}) =>
        FinanceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(name, style: theme.textTheme.bodySmall),
              const SizedBox(height: 2),
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(color: color),
              ),
              if (sub.isNotEmpty) Text(sub, style: theme.textTheme.bodySmall),
            ],
          ),
        );
    final open = [
      if (b.uncategorized > 0) 'bez kategorii ${zl(b.uncategorized)}',
      if (b.unknown > 0) 'nieznany rodzaj ${zl(b.unknown)}',
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        FinanceGrid(
          minWidth: 200,
          children: [
            tile('Wpływy', zl(b.income)),
            tile(
              'Wydatki',
              zl(b.expenses),
              sub: b.planned > 0 ? 'plan ${zl(b.planned)}' : '',
            ),
            tile('Nadwyżka', signedZl(b.surplus), color: colors.of(b.surplus)),
          ],
        ),
        if (open.isNotEmpty || b.clarify > 0) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (open.isNotEmpty) 'W wydatkach: ${open.join(', ')}.',
                    if (b.clarify > 0)
                      '${movementsCount(b.clarify)} tego miesiąca do '
                          'doprecyzowania.',
                  ].join(' '),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.tertiary,
                  ),
                ),
              ),
              if (b.clarify > 0)
                TextButton(
                  key: const Key('budget-to-clarify'),
                  onPressed: () =>
                      ref.read(financeViewProvider.notifier).state =
                          FinanceView.clarify,
                  child: const Text('Do doprecyzowania'),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (b.advice.isNotEmpty) ...[
          FinanceCard(
            title: 'Co z nadwyżką',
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
                              ? colors.down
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
          const SizedBox(height: 12),
        ],
        FinanceCard(
          title: 'Kategorie',
          about:
              'Wydane wobec planu miesiąca; kliknij plan, żeby go zmienić '
              '(pusty: tylko śledzenie).',
          child: _Categories(
            rows: b.categoriesOf('expense'),
            categories: categories,
          ),
        ),
        if (b
            .categoriesOf('income')
            .any((c) => c.spent > 0 || c.plan != null)) ...[
          const SizedBox(height: 12),
          FinanceCard(
            title: 'Wpływy według kategorii',
            child: _Categories(
              rows: b.categoriesOf('income'),
              categories: categories,
              income: true,
            ),
          ),
        ],
        const SizedBox(height: 12),
        FinanceCard(
          title: 'Dwanaście miesięcy',
          about:
              'Wpływy i wydatki miesiąc po miesiącu, do wybranego; '
              'najedź na miesiąc, by zobaczyć kwoty.',
          child: FinanceMonthBars(
            key: const Key('budget-months'),
            selected: month,
            months: [
              for (final m in b.months)
                if (parseMonth(m.month) case final d?)
                  MonthBar(month: d, income: m.income, expenses: m.expenses),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FinanceGrid(
          minWidth: 380,
          children: [
            FinanceCard(
              title: 'Poduszka',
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
              about: 'Wpłaty w tym roku według rejestru inwestycji.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (b.allowances.isEmpty)
                    const Text('Brak limitów na ten rok.'),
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
          ],
        ),
        const SizedBox(height: 12),
        FinanceCard(
          title: 'Konta',
          about:
              'Saldo wpisane i przesunięte o ruchy od tamtej chwili. '
              'Konta dodaje się i zmienia w przeglądarce.',
          child: _Accounts(accounts: accounts),
        ),
      ],
    );
  }
}

class _Categories extends ConsumerWidget {
  const _Categories({
    required this.rows,
    required this.categories,
    this.income = false,
  });

  final List<CategoryMonth> rows;
  final List<MoneyCategory> categories;
  final bool income;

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
    final colors = FinanceColors.of(context);
    final style = theme.textTheme.bodySmall;
    final sorted = [...rows]
      ..sort((a, b) {
        if (a.over != b.over) return a.over ? -1 : 1;
        return b.spent.compareTo(a.spent);
      });
    const flex = [4, 3, 3, 3, 5];
    Widget line(List<Widget> cells) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          for (final (i, c) in cells.indexed)
            Expanded(
              flex: flex[i],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Align(
                  alignment: i == 0 || i == 4
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: c,
                ),
              ),
            ),
        ],
      ),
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
    return Column(
      children: [
        line([
          t('Kategoria', bold: true),
          t(income ? 'Wpłynęło' : 'Wydano', bold: true),
          t('Plan', bold: true),
          t('Zostało', bold: true),
          t('', bold: true),
        ]),
        const Divider(height: 1),
        for (final c in sorted)
          line([
            t(
              c.count > 0 ? '${c.name} (${c.count})' : c.name,
              color: c.over ? colors.down : null,
              bold: c.over,
            ),
            t(zl(c.spent), color: c.over ? colors.down : null),
            TextButton(
              key: Key('plan-${c.id}'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 26),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: style,
              ),
              onPressed: () => _editPlan(context, ref, c),
              child: Text(c.plan == null ? 'ustaw' : zl(c.plan!)),
            ),
            t(
              c.left == null ? '—' : signedZl(c.left!),
              color: c.left == null ? null : colors.of(c.left!),
            ),
            c.plan == null
                ? const SizedBox.shrink()
                : FinanceFill(pct: c.usedPct, over: c.over),
          ]),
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
