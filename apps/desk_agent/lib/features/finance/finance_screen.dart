import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/finance/domain/finance.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/finance/budget_view.dart';
import 'package:desk_agent/features/finance/clarify_view.dart';
import 'package:desk_agent/features/finance/finance_cards.dart';
import 'package:desk_agent/features/finance/finance_chart.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/gem_view.dart';
import 'package:desk_agent/features/finance/movements_view.dart';

/// Finanse: the owner's money in five views. Inwestycje is the web UI's
/// Finance page to read (ADR-API-151 in personal-agent): gain since purchase
/// in the summaries, every chart the change within the range of the header;
/// purchases are entered on the web page. GEM shows the momentum rule's
/// signal (ADR-API-154); Do doprecyzowania, Ruchy and Budżet are the
/// household ledger (ADR-API-155), whose movements are settled here or in
/// the browser.
class FinanceScreen extends ConsumerWidget {
  const FinanceScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(deskConfigProvider).isConfigured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }
    final view = ref.watch(financeViewProvider);
    final preset = ref.watch(financePresetProvider);
    // The count on the switch: what waits to be settled.
    final open = ref.watch(clarifyMovementsProvider).valueOrNull?.length;
    final busy = switch (view) {
      FinanceView.investments => ref.watch(financeReportProvider).isLoading,
      FinanceView.gem => ref.watch(gemReportProvider).isLoading,
      FinanceView.clarify => ref.watch(clarifyMovementsProvider).isLoading,
      FinanceView.movements => ref.watch(movementsProvider).isLoading,
      FinanceView.budget => ref.watch(budgetProvider).isLoading,
    };
    void refresh() => switch (view) {
      FinanceView.investments => ref.invalidate(financeReportProvider),
      FinanceView.gem => ref.invalidate(gemReportProvider),
      _ => moneyChangedBy(ref.invalidate),
    };
    void addMovement() {
      final accounts = ref.read(moneyAccountsProvider).valueOrNull;
      final categories = ref.read(moneyCategoriesProvider).valueOrNull;
      if (accounts == null || categories == null) return;
      openMovementDialog(
        context,
        ref,
        accounts: accounts,
        categories: categories,
      );
    }

    return ShortcutScope(
      onRefresh: refresh,
      onNew: view == FinanceView.movements ? addMovement : null,
      newLabel: view == FinanceView.movements ? 'Dodaj ruch' : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Finanse',
            onRefresh: refresh,
            busy: busy,
            actions: [
              if (view == FinanceView.investments) ...[
                SegmentedButton<FinancePreset>(
                  key: const Key('finance-range'),
                  showSelectedIcon: false,
                  segments: [
                    for (final p in FinancePreset.values)
                      ButtonSegment(value: p, label: Text(p.label)),
                  ],
                  selected: {preset},
                  onSelectionChanged: (s) =>
                      ref.read(financePresetProvider.notifier).state = s.first,
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<FinanceView>(
                key: const Key('finance-view'),
                showSelectedIcon: false,
                segments: [
                  for (final v in FinanceView.values)
                    ButtonSegment(
                      value: v,
                      label: Text(
                        v == FinanceView.clarify && (open ?? 0) > 0
                            ? '${v.label} ($open)'
                            : v.label,
                      ),
                    ),
                ],
                selected: {view},
                onSelectionChanged: (s) =>
                    ref.read(financeViewProvider.notifier).state = s.first,
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: switch (view) {
              FinanceView.investments => const _Investments(),
              FinanceView.gem => const GemView(),
              FinanceView.clarify => const ClarifyView(),
              FinanceView.movements => const MovementsView(),
              FinanceView.budget => const BudgetView(),
            },
          ),
        ],
      ),
    );
  }
}

/// Inwestycje: the ledger valued day by day.
class _Investments extends ConsumerWidget {
  const _Investments();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(financeReportProvider);
    final preset = ref.watch(financePresetProvider);
    return report.when(
      skipLoadingOnReload: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => SectionError(
        message: '$e',
        onRetry: () => ref.invalidate(financeReportProvider),
      ),
      data: (r) =>
          r.isEmpty ? const _Empty() : _Body(report: r, range: preset.range(r)),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        'Rejestr jest pusty. Zakupy i wpłaty dopisuje się na stronie '
        'Finance w przeglądarce.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    ),
  );
}

/// Razem first, then the accounts as PA lists them.
List<(String, String?)> _accounts(FinanceReport r) => [
  ('Razem', null),
  for (final a in r.accounts) (a.account, a.account),
];

class _Body extends StatefulWidget {
  const _Body({required this.report, required this.range});

  final FinanceReport report;
  final FinanceRange range;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  /// The account of the value chart; null is Razem.
  String? _account;
  String? _asset;

  FinanceReport get r => widget.report;
  FinanceRange get range => widget.range;

  List<FinanceDay> _days(String? account) =>
      range.of(r.daysOf(account), (d) => d.day);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final codes = r.heldCodes();
    final asset = codes.contains(_asset)
        ? _asset
        : (codes.isEmpty ? null : codes.first);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RangeLine(period: FinancePeriod.of(_days(null))),
          if (r.missing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'PA nie ma jeszcze notowań: ${r.missing.join(', ')}.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.tertiary,
                ),
              ),
            ),
          const SizedBox(height: 12),
          FinanceGrid(
            minWidth: 260,
            children: [
              _Tile(
                name: 'Razem',
                sub: r.accounts.map((a) => a.account).join(' + '),
                summary: r.total,
                period: FinancePeriod.of(_days(null)),
              ),
              for (final a in r.accounts)
                _Tile(
                  name: a.account,
                  summary: a,
                  period: FinancePeriod.of(_days(a.account)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FinanceGrid(
            minWidth: 460,
            children: [_valueCard(colors), _changeCard(colors)],
          ),
          const SizedBox(height: 12),
          if (asset != null) _assetsCard(codes, asset, colors),
          const SizedBox(height: 12),
          FinanceCard(
            title: 'Pozycje od zakupu',
            about:
                'Koszt jednostek wobec ostatniego notowania; '
                'zakres ich nie zmienia.',
            child: _Positions(report: r),
          ),
          const SizedBox(height: 12),
          _goldCard(colors),
          const SizedBox(height: 12),
          Text(
            'Zakupy, wpłaty i sprzedaże dopisuje się na stronie Finance '
            'w przeglądarce.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _valueCard(FinanceColors colors) {
    final accounts = _accounts(r);
    final index = accounts.indexWhere((a) => a.$2 == _account);
    final color = colors.series[index % colors.series.length];
    final rows = _days(_account);
    final first = FinancePeriod.of(rows);
    final name = accounts[index].$1;
    return FinanceCard(
      title: 'Wartość i wpłaty',
      about:
          'Wartość konta każdego dnia (linia) i co na nie wpłacono '
          '(przerywana); różnica to zysk.',
      trailing: SegmentedButton<String?>(
        key: const Key('finance-account'),
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          for (final (label, key) in accounts)
            ButtonSegment(value: key, label: Text(label)),
        ],
        selected: {_account},
        onSelectionChanged: (s) => setState(() => _account = s.first),
      ),
      child: FinanceLineChart(
        key: const Key('finance-value'),
        label: 'Wartość: $name, i wpłaty',
        tick: amountTick,
        series: [
          FinanceSeries(
            name: 'Wartość',
            color: color,
            points: [for (final d in rows) (d.day, d.valuePln)],
          ),
          FinanceSeries(
            name: 'Wpłacono',
            color: colors.reference,
            dashed: true,
            step: true,
            points: [for (final d in rows) (d.day, d.paidInPln)],
          ),
        ],
        tip: (day) {
          final d = rows.firstWhere((x) => x.day == day);
          return [
            ('Wartość', zl(d.valuePln), color),
            ('Wpłacono', zl(d.paidInPln), colors.reference),
            if (first != null) ...[
              ('Zmiana w okresie', pct(first.pctAt(d)), null),
              (
                'Zysk w okresie',
                signedZl(d.gainPln - first.first.gainPln),
                null,
              ),
            ],
            ('Zysk od zakupu', signedZl(d.gainPln), null),
          ];
        },
      ),
    );
  }

  Widget _changeCard(FinanceColors colors) {
    final lines = [
      for (final (i, (name, key)) in _accounts(r).indexed)
        (name, colors.series[i % colors.series.length], _days(key)),
    ];
    return FinanceCard(
      title: 'Zmiana w okresie',
      about:
          'Każda linia zaczyna od 0 na początku okresu. Ważona czasem: '
          'wpłaty w okresie nie są wzrostem.',
      child: FinanceLineChart(
        key: const Key('finance-change'),
        label: 'Zmiana kont od początku okresu',
        tick: pctTick,
        zero: true,
        ends: true,
        series: [
          for (final (name, color, rows) in lines)
            if (FinancePeriod.of(rows) case final p?)
              FinanceSeries(
                name: name,
                color: color,
                points: [for (final d in rows) (d.day, p.pctAt(d))],
              ),
        ],
        tip: (day) => [
          for (final (name, color, rows) in lines)
            if (FinancePeriod.of(rows) case final p?)
              (
                name,
                switch (rows.where((d) => d.day == day)) {
                  final hit when hit.isNotEmpty =>
                    '${pct(p.pctAt(hit.first))} · '
                        '${signedZl(hit.first.gainPln - p.first.gainPln)}',
                  _ => '–',
                },
                color,
              ),
        ],
      ),
    );
  }

  Widget _assetsCard(List<String> codes, String asset, FinanceColors colors) {
    final theme = Theme.of(context);
    final bars = <(String, String, double)>[
      for (final c in codes)
        if (range.of(r.holdingsOf(c), (h) => h.day) case final h
            when h.isNotEmpty)
          (c, c, plnChangePct(h.first, h.last)),
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    final rows = range.of(r.holdingsOf(asset), (h) => h.day);
    final ins = r.instrument(asset);
    final foreign = ins.currency != 'PLN';
    Widget kv(String k, String v, [double? sign]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(k, style: theme.textTheme.bodySmall)),
          Text(
            v,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: sign == null ? null : colors.of(sign),
            ),
          ),
        ],
      ),
    );
    Widget details() {
      if (rows.isEmpty) return const Text('Brak notowań w tym okresie.');
      final a = rows.first, b = rows.last;
      final pc = priceChangePct(a, b), pl = plnChangePct(a, b);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ins.name, style: theme.textTheme.titleSmall),
          Text(
            [ins.market, ins.isin].where((s) => s.isNotEmpty).join(' · '),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          kv(
            'Jednostki',
            b.accounts.entries
                .map((e) => '${e.key} ${units(e.value)}')
                .join(', '),
          ),
          kv('Cena ${shortDay(b.day)}', '${number(b.price)} ${ins.currency}'),
          kv('Wartość', zl(b.valuePln)),
          kv('Koszt', zl(b.costPln)),
          kv(
            'Zmiana wartości w okresie',
            signedZl(b.gainPln - a.gainPln),
            b.gainPln - a.gainPln,
          ),
          kv('Cena w okresie (${ins.currency})', pct(pc), pc),
          if (foreign) kv('W złotych w okresie', pct(pl), pl),
          kv('Zysk od zakupu', signedZl(b.gainPln), b.gainPln),
        ],
      );
    }

    final series = [
      if (rows.isNotEmpty) ...[
        FinanceSeries(
          name: 'W ${ins.currency}',
          color: colors.series[0],
          points: [
            for (final h in rows) (h.day, priceChangePct(rows.first, h)),
          ],
        ),
        if (foreign)
          FinanceSeries(
            name: 'W PLN',
            color: colors.series[1],
            points: [
              for (final h in rows) (h.day, plnChangePct(rows.first, h)),
            ],
          ),
      ],
    ];
    return FinanceCard(
      title: 'Aktywa',
      about:
          'Zmiana w złotych każdego aktywa w okresie; kliknij, by zobaczyć '
          'jedno. Wszystkie konta razem.',
      child: FinanceGrid(
        minWidth: 300,
        children: [
          FinanceBars(
            rows: bars,
            selected: asset,
            onTap: (c) => setState(() => _asset = c),
          ),
          details(),
          FinanceLineChart(
            key: const Key('finance-asset'),
            label: 'Zmiana ceny $asset od początku okresu',
            tick: pctTick,
            zero: true,
            ends: foreign,
            height: 190,
            series: series,
            tip: (day) => [
              for (final s in series)
                (
                  s.name,
                  switch (s.points.where((p) => p.$1 == day)) {
                    final hit when hit.isNotEmpty => pct(hit.first.$2),
                    _ => '–',
                  },
                  s.color,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _goldCard(FinanceColors colors) {
    final rows = range.of(r.gold, (g) => g.day);
    return FinanceCard(
      title: 'Złoto: cena 1 g w NBP',
      about:
          'Próba 1000, w złotych. Złota fizycznego nie ma jeszcze w '
          'rejestrze.',
      child: FinanceLineChart(
        key: const Key('finance-gold'),
        label: 'Cena 1 g złota w NBP',
        tick: (v) => '${number(v, 0)} zł',
        height: 170,
        series: [
          FinanceSeries(
            name: 'zł/g',
            color: colors.series[0],
            points: [for (final g in rows) (g.day, g.plnPerGram)],
          ),
        ],
        tip: (day) {
          final g = rows.firstWhere((x) => x.day == day);
          return [
            ('1 g', zl(g.plnPerGram), colors.series[0]),
            ('1 uncja', zl(g.plnPerGram * 31.1035), null),
            (
              'W okresie',
              pct((g.plnPerGram / rows.first.plnPerGram - 1) * 100),
              null,
            ),
          ];
        },
      ),
    );
  }
}

class _RangeLine extends StatelessWidget {
  const _RangeLine({required this.period});

  final FinancePeriod? period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = period;
    if (p == null) {
      return Text(
        'W tym okresie nie było sesji.',
        style: theme.textTheme.bodyMedium,
      );
    }
    final colors = FinanceColors.of(context);
    final strong = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    return Text.rich(
      key: const Key('finance-range-line'),
      TextSpan(
        style: theme.textTheme.bodyMedium,
        children: [
          TextSpan(
            text: 'Portfel od ${day(p.first.day)} do ${day(p.last.day)}: ',
          ),
          TextSpan(
            text: pct(p.pct),
            style: strong?.copyWith(color: colors.of(p.pct)),
          ),
          const TextSpan(text: ', czyli '),
          TextSpan(
            text: signedZl(p.pln),
            style: strong?.copyWith(color: colors.of(p.pln)),
          ),
          TextSpan(
            text:
                '; wartość ${zl(p.first.valuePln)} → ${zl(p.last.valuePln)}, '
                'wpłaty w okresie ${zl(p.paidIn)}.',
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.name,
    required this.summary,
    required this.period,
    this.sub = '',
  });

  final String name;
  final String sub;
  final FinanceSummary summary;
  final FinancePeriod? period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final s = summary;
    final p = period;
    Widget kv(String k, String v, [double? sign]) => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Expanded(child: Text(k, style: theme.textTheme.bodySmall)),
          Text(
            v,
            style: theme.textTheme.bodySmall?.copyWith(
              color: sign == null ? null : colors.of(sign),
            ),
          ),
        ],
      ),
    );
    return FinanceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sub.isEmpty ? name : '$name · $sub',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 2),
          Text(zl(s.valuePln), style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          kv('Wpłacono', zl(s.paidInPln)),
          kv(
            'Zysk od zakupu',
            '${signedZl(s.gainPln)} · ${pct(s.gainPct)}',
            s.gainPln,
          ),
          if (s.payoutTax > 0)
            kv(
              'Po ${number(s.payoutTax * 100, 0)} % podatku przy wypłacie',
              zl(s.valueNetPln),
            ),
          if (s.cashPln != 0) kv('Gotówka', zl(s.cashPln)),
          const Divider(height: 12),
          kv(
            'W okresie',
            p == null ? '–' : '${pct(p.pct)} · ${signedZl(p.pln)}',
            p?.pln,
          ),
        ],
      ),
    );
  }
}

class _Positions extends StatelessWidget {
  const _Positions({required this.report});

  final FinanceReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final style = theme.textTheme.bodySmall;
    final ps = [...report.positions]
      ..sort(
        (a, b) => a.account.compareTo(b.account) != 0
            ? a.account.compareTo(b.account)
            : b.valuePln.compareTo(a.valuePln),
      );
    const flex = [2, 5, 2, 3, 3, 3, 2, 2];
    Widget line(List<String> cells, {bool bold = false, double? sign}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              for (final (i, c) in cells.indexed)
                Expanded(
                  flex: flex[i],
                  child: Text(
                    c,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: i < 2 ? TextAlign.start : TextAlign.end,
                    style: style?.copyWith(
                      fontWeight: bold ? FontWeight.w600 : null,
                      color: (i == 5 || i == 6) && sign != null
                          ? colors.of(sign)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        );
    return Column(
      children: [
        line(const [
          'Konto', 'Instrument', 'Jedn.', 'Koszt', 'Wartość', 'Zysk', //
          'Zysk %', 'Udział %',
        ], bold: true),
        const Divider(height: 1),
        for (final p in ps)
          line([
            p.account,
            report.instrument(p.code).name,
            units(p.qty),
            number(p.costPln),
            number(p.valuePln),
            signedZl(p.gainPln),
            pct(p.gainPct),
            number(p.sharePct, 1),
          ], sign: p.gainPln),
      ],
    );
  }
}
