import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/charts/charts_providers.dart';
import 'package:desk_agent/features/charts/day_panel.dart';
import 'package:desk_agent/features/charts/metric_charts.dart';
import 'package:desk_agent/features/charts/metric_words.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';

/// Wykresy: the owner's numbers against their own past, the same page as the
/// web UI's Dashboards, from `GET /metrics`. What needs attention first, then
/// the last 30 days, a chart per main metric, one day, and folded the rarer
/// charts and all of it as a table (Z13).
class ChartsScreen extends ConsumerWidget {
  const ChartsScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(deskConfigProvider).isConfigured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }
    final report = ref.watch(metricsReportProvider);
    final range = ref.watch(chartsRangeProvider);
    void refresh() {
      ref.invalidate(metricsReportProvider);
      ref.invalidate(metricsDayProvider);
    }

    return ShortcutScope(
      onRefresh: refresh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Wykresy',
            onRefresh: refresh,
            busy: report.isLoading,
            actions: [
              SegmentedButton<int>(
                key: const Key('charts-range'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 30, label: Text('30 dni')),
                  ButtonSegment(value: 90, label: Text('90 dni')),
                  ButtonSegment(value: 365, label: Text('Rok')),
                ],
                selected: {range},
                onSelectionChanged: (s) =>
                    ref.read(chartsRangeProvider.notifier).state = s.first,
              ),
              const SizedBox(width: 8),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: report.when(
              // Another range keeps the charts shown until its own come.
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => SectionError(message: '$e', onRetry: refresh),
              data: (r) => _Body(report: r),
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.report});

  final MetricsReport report;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  final _day = GlobalKey();

  void _open(DateTime day) {
    ref.read(chartsDayProvider.notifier).state = day;
    final panel = _day.currentContext;
    if (panel == null) return;
    Scrollable.ensureVisible(
      panel,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 250),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final shown = [
      for (final m in report.metrics)
        if (isShown(m)) m,
    ];
    final asOf = report.asOf;
    final day =
        ref.watch(chartsDayProvider) ??
        DateTime(asOf.year, asOf.month, asOf.day - 1);
    final tiles = [
      for (final key in _tileKeys) ...shown.where((m) => m.key == key),
    ];
    final main = [
      for (final key in _mainKeys) ...shown.where((m) => m.key == key),
    ];
    // Nothing of the main ones: the rest is not hidden behind a fold.
    final rest = main.isEmpty
        ? const <Metric>[]
        : [
            for (final m in shown)
              if (!main.contains(m)) m,
          ];
    final charts = main.isEmpty ? shown : main;
    Widget cards(List<Metric> metrics, {bool folded = false}) => _Grid(
      minWidth: 440,
      children: [
        for (final m in metrics)
          _ChartCard(
            metric: m,
            selected: day,
            onDay: _open,
            folded: folded,
          ),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ostatnie 30 pełnych dni na tle roku przed nimi.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (tiles.isNotEmpty)
            SignalTiles(tiles: [for (final m in tiles) _tile(m)]),
          _Attention(report: report),
          cards(charts),
          const SizedBox(height: 12),
          DayPanel(key: _day, day: day, report: report),
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: FoldRow(
              fold: 'charts-rest',
              index: 0,
              icon: Icons.insights_outlined,
              title: rest.isEmpty
                  ? 'Wszystkie liczby'
                  : 'Pozostałe: ${[
                      for (final m in rest) metricNames[m.key]!.$1.toLowerCase(),
                    ].join(', ')}',
              line: rest.isEmpty ? 'w tabeli' : 'i wszystkie liczby w tabeli',
            ),
          ),
          if (ref.watch(foldOpenProvider('charts-rest'))) ...[
            const SizedBox(height: 12),
            if (rest.isNotEmpty) ...[
              _Grid(
                minWidth: 170,
                children: [for (final m in rest) _Headline(metric: m)],
              ),
              const SizedBox(height: 12),
              cards(rest, folded: true),
              const SizedBox(height: 12),
            ],
            _Tables(metrics: shown),
          ],
        ],
      ),
    );
  }

  Widget _tile(Metric m) {
    final value = m.headline.value;
    final word = _againstRange(m);
    return SignalTile(
      key: Key('tile-${m.key}'),
      icon: switch (m.key) {
        'sleep' => Icons.bedtime_outlined,
        'body_battery' => Icons.battery_charging_full,
        'steps' => Icons.directions_walk,
        _ => Icons.local_fire_department_outlined,
      },
      label: m.key == 'body_battery' ? 'Body Battery' : metricNames[m.key]!.$1,
      value: [
        value == null ? '–' : metricUnits[m.unit]!.value(value),
        if (word.isNotEmpty) word,
      ].join(' · '),
      tone: _tone(m),
    );
  }
}

/// The numbers of the tiles on top, and the charts not folded (Z13).
const _tileKeys = ['sleep', 'body_battery', 'steps', 'active_kcal'];
const _mainKeys = ['sleep', 'steps', 'body_battery', 'home_temperature'];

/// The last 30 days against the owner's usual range; empty while it is not
/// known.
String _againstRange(Metric m) {
  final value = m.headline.value, low = m.usualLow, high = m.usualHigh;
  if (value == null || low == null || high == null) return '';
  final unit = metricUnits[m.unit]!;
  if (value < low) return unit.less;
  return value > high ? unit.more : 'w normie';
}

/// Less sleep, steps or strength than usual asks for a look; as much or more
/// is good. The other numbers are neither.
SignalTone _tone(Metric m) {
  const more = {'sleep', 'body_battery', 'steps'};
  final word = _againstRange(m);
  if (word.isEmpty || !more.contains(m.key)) return SignalTone.none;
  return word == metricUnits[m.unit]!.less
      ? SignalTone.waiting
      : SignalTone.moved;
}

/// Children in rows of equal width, as many as fit at [minWidth] each.
class _Grid extends StatelessWidget {
  const _Grid({required this.minWidth, required this.children});

  final double minWidth;
  final List<Widget> children;

  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final width = minWidth * MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, box) {
        final n = ((box.maxWidth + _gap) / (width + _gap)).floor().clamp(
          1,
          children.isEmpty ? 1 : children.length,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i += n) ...[
              if (i > 0) const SizedBox(height: _gap),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var j = i; j < i + n; j++) ...[
                    if (j > i) const SizedBox(width: _gap),
                    Expanded(
                      child: j < children.length
                          ? children[j]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.fill});

  final Widget child;
  final Color? fill;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: fill,
    child: Padding(padding: const EdgeInsets.all(14), child: child),
  );
}

/// One metric's last 30 days as a number, and how it stands against usual.
class _Headline extends StatelessWidget {
  const _Headline({required this.metric});

  final Metric metric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final h = metric.headline;
    final value = h.value;
    var name = metricNames[metric.key]!.$1;
    var big = value == null ? '–' : metricUnits[metric.unit]!.value(value);
    var note = againstUsual(metric);
    if (metric.key == 'hours') {
      name = 'Poza domem';
      final office = h.parts['office'] ?? 0;
      final away = office + (h.parts['elsewhere'] ?? 0);
      big = h.parts.isEmpty ? '–' : '${number(away)} h';
      note = h.parts.isEmpty
          ? 'za mało dni'
          : 'w tygodniu, z tego ${number(office)} h w biurze';
    }
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(big, maxLines: 1, style: theme.textTheme.titleLarge),
          const SizedBox(height: 2),
          // Two lines always, so the tiles of a row are equally tall.
          Text('$note\n', maxLines: 2, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.metric,
    required this.selected,
    required this.onDay,
    required this.folded,
  });

  final Metric metric;
  final DateTime selected;
  final void Function(DateTime) onDay;

  /// Under the fold, where the numbers stand over the charts.
  final bool folded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (name, question) = metricNames[metric.key]!;
    final value = metric.headline.value;
    final ink = toneColors(context, _tone(metric))?.ink;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(question, style: theme.textTheme.titleMedium),
              ),
              if (!folded && value != null)
                Text(
                  metricUnits[metric.unit]!.value(value),
                  style: theme.textTheme.titleMedium?.copyWith(color: ink),
                ),
            ],
          ),
          Text('$name. ${aboutMetric(metric)}',
              style: theme.textTheme.bodySmall),
          // A metric of parts has no one number.
          if (!folded && (value != null || metric.headline.parts.isEmpty))
            Text(
              'Ostatnie 30 dni: ${againstUsual(metric)}.',
              style: theme.textTheme.bodySmall?.copyWith(color: ink),
            ),
          const SizedBox(height: 10),
          MetricChart(
            key: Key('chart-${metric.key}'),
            metric: metric,
            selected: selected,
            onDay: onDay,
            tint: ink,
          ),
          ChartLegend(bucket: metric.bucket, tint: ink),
        ],
      ),
    );
  }
}

/// Sources and devices that stopped or run low. A device can be muted: it
/// moves to the folded list under them.
class _Attention extends ConsumerStatefulWidget {
  const _Attention({required this.report});

  final MetricsReport report;

  @override
  ConsumerState<_Attention> createState() => _AttentionState();
}

class _AttentionState extends ConsumerState<_Attention> {
  bool _showMuted = false;
  bool _busy = false;

  Future<void> _mute(String subject, {required bool muted}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(metricsRepositoryProvider)
          .setMuted(subject, muted: muted);
      if (mounted) ref.invalidate(metricsReportProvider);
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie udało się: $e')));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = widget.report.muted;
    final asks = [
      for (final a in widget.report.attention)
        if (attentionText(a) case final text?) (a, text),
    ];
    if (asks.isEmpty && muted.isEmpty) return const SizedBox.shrink();
    final colors = asks.isEmpty
        ? null
        : toneColors(context, SignalTone.waiting);
    Widget row(Widget text, String button, String subject, bool mute) => Row(
      children: [
        Expanded(child: text),
        TextButton(
          key: Key('${mute ? 'mute' : 'unmute'}-$subject'),
          onPressed: _busy ? null : () => _mute(subject, muted: mute),
          child: Text(button),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _Card(
        fill: colors?.fill,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (asks.isNotEmpty)
              Row(
                children: [
                  Icon(Icons.warning_amber, size: 20,
                      color: colors?.ink),
                  const SizedBox(width: 8),
                  Text(
                    'Wymaga uwagi',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors?.ink,
                    ),
                  ),
                ],
              ),
            for (final (a, text) in asks)
              a.mutable
                  ? row(
                      Text('${attentionName(a)} $text'),
                      'Wycisz',
                      a.subject,
                      true,
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('${attentionName(a)} $text'),
                    ),
            if (muted.isNotEmpty)
              TextButton.icon(
                key: const Key('show-muted'),
                onPressed: () => setState(() => _showMuted = !_showMuted),
                icon: Icon(_showMuted ? Icons.expand_less : Icons.expand_more),
                label: Text('Wyciszone: ${muted.length}'),
              ),
            if (_showMuted)
              for (final d in muted)
                row(Text(d.name), 'Przywróć', d.subject, false),
          ],
        ),
      ),
    );
  }
}

/// Every number of the charts as text, folded; built only when open.
class _Tables extends StatefulWidget {
  const _Tables({required this.metrics});

  final List<Metric> metrics;

  @override
  State<_Tables> createState() => _TablesState();
}

class _TablesState extends State<_Tables> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    List<Metric> of(String bucket) => [
      for (final m in widget.metrics)
        if (m.bucket == bucket && m.points.isNotEmpty) m,
    ];
    String value(Metric m, MetricPoint p) {
      final v = p.value;
      return v == null ? '–' : metricUnits[m.unit]!.value(v);
    }

    // Days may differ between metrics only by a bug; the first one's lead.
    Widget table(String first, List<Metric> ms) => _NumberTable(
      header: [first, for (final m in ms) metricNames[m.key]!.$1],
      rows: [
        for (var i = ms.first.points.length - 1; i >= 0; i--)
          [
            ms.first.bucket == 'month'
                ? monthName(ms.first.points[i].at, year: true)
                : fullDay(ms.first.points[i].at),
            for (final m in ms)
              i < m.points.length ? value(m, m.points[i]) : '–',
          ],
      ],
      style: style,
    );
    final days = of('day'), weeks = of('week'), months = of('month');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          key: const Key('charts-table'),
          onPressed: () => setState(() => _open = !_open),
          icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
          label: const Text('Wszystkie liczby w tabeli'),
        ),
        if (_open) ...[
          if (days.isNotEmpty) table('Dzień', days),
          for (final m in weeks)
            _NumberTable(
              header: ['Tydzień od', for (final (_, name) in placeParts) name],
              rows: [
                for (final p in m.points.reversed)
                  [
                    fullDay(p.at),
                    for (final (key, _) in placeParts)
                      hoursText(awakeParts(p.parts, p.asleep)[key] ?? 0),
                  ],
              ],
              style: style,
            ),
          if (months.isNotEmpty) table('Miesiąc', months),
        ],
      ],
    );
  }
}

class _NumberTable extends StatelessWidget {
  const _NumberTable({required this.header, required this.rows, this.style});

  final List<String> header;
  final List<List<String>> rows;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    Widget line(List<String> cells, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          for (final (i, c) in cells.indexed)
            Expanded(
              child: Text(
                c,
                textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                style: bold
                    ? style?.copyWith(fontWeight: FontWeight.w600)
                    : style,
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Column(
        children: [
          line(header, bold: true),
          const Divider(height: 1),
          SizedBox(
            height: (rows.length * 26.0).clamp(0, 320).toDouble(),
            child: ListView.builder(
              primary: false,
              itemCount: rows.length,
              itemBuilder: (_, i) => line(rows[i]),
            ),
          ),
        ],
      ),
    );
  }
}
