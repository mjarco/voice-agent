import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

import 'package:desk_agent/features/charts/metric_words.dart';

/// The charts' colours, checked for colour blindness on the card's surface in
/// both themes. A colour belongs to a part, never to its rank.
class ChartColors {
  const ChartColors({
    required this.series,
    required this.parts,
    required this.line,
    required this.band,
    required this.grid,
    required this.label,
    required this.surface,
    required this.hover,
  });

  /// [tint] draws the days and their average in a signal's colour (Z13).
  factory ChartColors.of(BuildContext context, {Color? tint}) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    final blue = Color(dark ? 0xFF338CED : 0xFF257DE0);
    return ChartColors(
      series: tint ?? blue,
      parts: {
        'sleep': Color(dark ? 0xFFE24D8B : 0xFFEE7FAC),
        'home': blue,
        'office': Color(dark ? 0xFFE76624 : 0xFFF47230),
        'elsewhere': Color(dark ? 0xFF00A888 : 0xFF00B894),
        'unknown': s.outlineVariant,
      },
      line: tint ?? s.onSurface,
      band: s.onSurface.withValues(alpha: 0.08),
      grid: s.outlineVariant.withValues(alpha: 0.5),
      label: s.onSurfaceVariant,
      surface: s.surfaceContainerLow,
      hover: s.onSurface.withValues(alpha: 0.10),
    );
  }

  final Color series;
  final Map<String, Color> parts;
  final Color line;
  final Color band;
  final Color grid;
  final Color label;
  final Color surface;
  final Color hover;
}

/// Where the points stand: [n] slots of equal width, and the axis [ticks].
class ChartScale {
  ChartScale({
    required this.size,
    required this.n,
    required this.ticks,
    required this.left,
    required this.bottom,
  });

  static const top = 8.0;
  static const right = 6.0;

  final Size size;
  final int n;
  final List<double> ticks;
  final double left;
  final double bottom;

  double get width => math.max(1, size.width - left - right);
  double get height => math.max(1, size.height - top - bottom);
  double get slot => width / n;
  double x(int i) => left + i * slot;
  double middle(int i) => x(i) + slot / 2;
  double y(double v) =>
      top + height * (1 - (v - ticks.first) / (ticks.last - ticks.first));

  /// The slot under [dx], or null outside the plot.
  int? at(double dx) {
    final i = ((dx - left) / slot).floor();
    return n == 0 || i < 0 || i >= n ? null : i;
  }
}

/// The chart of one metric: its bucket says the form. Hovering a day, a week
/// or a month says its numbers; clicking a day calls [onDay].
class MetricChart extends StatefulWidget {
  const MetricChart({
    super.key,
    required this.metric,
    this.selected,
    this.onDay,
    this.tint,
  });

  final Metric metric;
  final Color? tint;

  /// The day shown under the charts, marked here.
  final DateTime? selected;
  final void Function(DateTime day)? onDay;

  @override
  State<MetricChart> createState() => _MetricChartState();
}

class _MetricChartState extends State<MetricChart> {
  int? _hover;

  static const _height = 190.0;
  static const _tipWidth = 230.0;

  @override
  void didUpdateWidget(MetricChart old) {
    super.didUpdateWidget(old);
    if (old.metric != widget.metric) _hover = null;
  }

  List<double> _ticks() {
    final m = widget.metric;
    if (m.bucket == 'week') return const [0, 42, 84, 126, 168];
    if (m.key == 'body_battery') return const [0, 25, 50, 75, 100];
    final all = [
      for (final p in m.points)
        for (final v in [p.value, p.trend, p.low, p.high]) ?v,
      ?m.usualLow,
      ?m.usualHigh,
    ];
    final fromZero =
        m.bucket == 'month' || m.key == 'steps' || m.key == 'active_kcal';
    return axisTicks(
      fromZero ? 0 : all.reduce(math.min),
      math.max(all.reduce(math.max), fromZero ? 1 : double.negativeInfinity),
      m.unit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metric;
    final theme = Theme.of(context);
    if (!m.points.any((p) => p.value != null || p.parts.isNotEmpty)) {
      return SizedBox(
        height: 60,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Brak danych w tym okresie.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    final ticks = _ticks();
    final style = theme.textTheme.labelSmall!;
    final scaler = MediaQuery.textScalerOf(context);
    final colors = ChartColors.of(context, tint: widget.tint);
    TextPainter text(String s) => TextPainter(
      text: TextSpan(
        text: s,
        style: style.copyWith(color: colors.label),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final marks = [for (final t in ticks) text(metricUnits[m.unit]!.tick(t))];
    final left = marks.map((t) => t.width).reduce(math.max) + 10;

    return LayoutBuilder(
      builder: (context, box) {
        final scale = ChartScale(
          size: Size(box.maxWidth, _height),
          n: m.points.length,
          ticks: ticks,
          left: left,
          bottom: marks.first.height + 8,
        );
        final hover = _hover;
        final day = m.bucket == 'day' ? widget.onDay : null;
        return Semantics(
          label: '${metricNames[m.key]!.$1}: ${_spoken(m)}',
          image: true,
          child: MouseRegion(
            cursor: day == null ? MouseCursor.defer : SystemMouseCursors.click,
            onHover: (e) {
              final i = scale.at(e.localPosition.dx);
              if (i != _hover) setState(() => _hover = i);
            },
            onExit: (_) => setState(() => _hover = null),
            child: GestureDetector(
              onTapUp: day == null
                  ? null
                  : (e) {
                      final i = scale.at(e.localPosition.dx);
                      if (i != null) day(m.points[i].at);
                    },
              child: SizedBox(
                height: _height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CustomPaint(
                      size: scale.size,
                      painter: _ChartPainter(
                        metric: m,
                        scale: scale,
                        marks: marks,
                        text: text,
                        colors: colors,
                        hover: hover,
                        selected: widget.selected,
                      ),
                    ),
                    if (hover != null && hover < m.points.length)
                      Positioned(
                        top: 0,
                        left: scale.middle(hover) > box.maxWidth / 2
                            ? math.max(0, scale.middle(hover) - _tipWidth - 12)
                            : scale.middle(hover) + 12,
                        width: _tipWidth,
                        child: IgnorePointer(
                          child: Align(
                            alignment: scale.middle(hover) > box.maxWidth / 2
                                ? Alignment.topRight
                                : Alignment.topLeft,
                            child: _Tip(lines: pointLines(m, m.points[hover])),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _spoken(Metric m) {
    final v = m.headline.value;
    return v == null
        ? aboutMetric(m)
        : '${metricUnits[m.unit]!.value(v)}, ${againstUsual(m)}';
  }
}

/// What the pointer says of a point: its time first, then its numbers.
List<String> pointLines(Metric m, MetricPoint p) {
  final u = metricUnits[m.unit]!;
  final value = p.value;
  final low = p.low, high = p.high, trend = p.trend;
  switch (m.bucket) {
    case 'week':
      return [
        'Tydzień od ${shortDay(p.at)} ${p.at.year}'
            '${p.partial ? ', niepełny' : ''}',
        for (final (key, name) in placeParts)
          '$name: ${hoursText(awakeParts(p.parts, p.asleep)[key] ?? 0)}',
      ];
    case 'month':
      return [
        '${monthName(p.at, year: true)}${p.partial ? ', niepełny' : ''}',
        if (value != null) u.value(value),
        if (p.unpriced > 0) 'Bez znanej ceny: ${p.unpriced}',
      ];
    default:
      return [
        fullDay(p.at),
        value == null
            ? 'Brak danych'
            : '${u.value(value)}${p.partial ? ', jak dotąd' : ''}',
        if (low != null && high != null)
          'Od ${u.value(low)} do ${u.value(high)}',
        if (trend != null) 'Średnia z 7 dni: ${u.value(trend)}',
      ];
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, line) in lines.indexed)
              Text(
                line,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onInverseSurface,
                  fontWeight: i == 0 ? FontWeight.w600 : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.metric,
    required this.scale,
    required this.marks,
    required this.text,
    required this.colors,
    required this.hover,
    required this.selected,
  });

  final Metric metric;
  final ChartScale scale;
  final List<TextPainter> marks;
  final TextPainter Function(String) text;
  final ChartColors colors;
  final int? hover;
  final DateTime? selected;

  List<MetricPoint> get points => metric.points;

  @override
  void paint(Canvas canvas, Size size) {
    _axes(canvas);
    for (final i in {
      ?hover,
      if (metric.bucket == 'day' && selected != null)
        points.indexWhere((p) => p.at == selected),
    }) {
      if (i < 0 || i >= points.length) continue;
      canvas.drawRect(
        Rect.fromLTWH(
          scale.middle(i) - math.max(scale.slot, 2) / 2,
          ChartScale.top,
          math.max(scale.slot, 2),
          scale.height,
        ),
        Paint()..color = colors.hover,
      );
    }
    switch (metric.bucket) {
      case 'week':
        _weeks(canvas);
      case 'month':
        _months(canvas);
      default:
        _days(canvas);
    }
  }

  void _axes(Canvas canvas) {
    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    final right = scale.left + scale.width;
    for (final (i, t) in scale.ticks.indexed) {
      final y = scale.y(t);
      canvas.drawLine(Offset(scale.left, y), Offset(right, y), grid);
      marks[i].paint(
        canvas,
        Offset(scale.left - marks[i].width - 6, y - marks[i].height / 2),
      );
    }
    String name(int i) => metric.bucket == 'month'
        ? monthName(points[i].at)
        : shortDay(points[i].at);
    final width = text('28 paź').width + 24;
    final every = math.max(1, (width / scale.slot).ceil());
    for (var i = 0; i < points.length; i += every) {
      final t = text(name(i));
      final x = scale.middle(i) - t.width / 2;
      if (x + t.width > scale.size.width) continue;
      t.paint(
        canvas,
        Offset(math.max(0, x), scale.size.height - t.height),
      );
    }
  }

  /// Each day a faint dot, the mean of seven days a line, the usual range a
  /// band; the day's lowest and highest, where known, a thin bar.
  void _days(Canvas canvas) {
    final low = metric.usualLow, high = metric.usualHigh;
    if (low != null && high != null) {
      canvas.drawRect(
        Rect.fromLTRB(
          scale.left,
          scale.y(high),
          scale.left + scale.width,
          math.max(scale.y(low), scale.y(high) + 1),
        ),
        Paint()..color = colors.band,
      );
    }
    final n = points.length;
    final radius = n > 200 ? 1.6 : (n > 60 ? 2.4 : 3.2);
    final span = Paint()
      ..color = colors.series.withValues(alpha: 0.3)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (scale.slot - 2).clamp(1, 4).toDouble();
    final dot = Paint()..color = colors.series.withValues(alpha: 0.55);
    final open = Paint()
      ..color = colors.series
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final line = Path();
    var pen = false;
    for (final (i, p) in points.indexed) {
      final x = scale.middle(i);
      final pl = p.low, ph = p.high, v = p.value, t = p.trend;
      if (pl != null && ph != null) {
        canvas.drawLine(Offset(x, scale.y(pl)), Offset(x, scale.y(ph)), span);
      }
      if (v != null) {
        canvas.drawCircle(
          Offset(x, scale.y(v)),
          p.partial ? radius + 0.6 : radius,
          p.partial ? open : dot,
        );
      }
      if (t == null) {
        pen = false;
        continue;
      }
      pen ? line.lineTo(x, scale.y(t)) : line.moveTo(x, scale.y(t));
      pen = true;
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = colors.line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  void _weeks(Canvas canvas) {
    final w = (scale.slot - 3).clamp(1, 34).toDouble();
    for (final (i, p) in points.indexed) {
      var sum = 0.0;
      final parts = awakeParts(p.parts, p.asleep);
      for (final (key, _) in placeParts) {
        final v = parts[key] ?? 0;
        if (v < 0.05) continue;
        final top = scale.y(sum + v);
        final h = scale.y(sum) - top;
        sum += v;
        canvas.drawRect(
          Rect.fromLTWH(
            scale.middle(i) - w / 2,
            top,
            w,
            // The gap between parts is the card showing through.
            h > 5 ? h - 2 : math.max(0.8, h),
          ),
          Paint()..color = colors.parts[key]!,
        );
      }
    }
  }

  void _months(Canvas canvas) {
    final w = (scale.slot - 4).clamp(1, 34).toDouble();
    for (final (i, p) in points.indexed) {
      final v = p.value;
      if (v == null || v <= 0) continue;
      final top = scale.y(v), base = scale.y(0);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(
            scale.middle(i) - w / 2,
            top,
            scale.middle(i) + w / 2,
            base,
          ),
          topLeft: Radius.circular(math.min(4, base - top)),
          topRight: Radius.circular(math.min(4, base - top)),
        ),
        Paint()
          ..color = colors.series.withValues(alpha: p.partial ? 0.55 : 1),
      );
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.metric != metric ||
      old.hover != hover ||
      old.selected != selected ||
      old.scale.size != scale.size ||
      old.scale.left != scale.left ||
      old.colors.label != colors.label;
}

/// What the marks of a chart mean, under it.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.bucket, this.tint});

  final String bucket;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context, tint: tint);
    final style = Theme.of(context).textTheme.bodySmall;
    Widget item(Widget mark, String name) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [mark, const SizedBox(width: 6), Text(name, style: style)],
    );
    Widget box(Color c, double w, double h, [double r = 2]) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(r),
      ),
    );
    final items = switch (bucket) {
      'day' => [
        item(box(colors.series.withValues(alpha: 0.6), 8, 8, 4), 'Jeden dzień'),
        item(box(colors.line, 14, 2, 1), 'Średnia z 7 dni'),
        item(box(colors.band, 14, 10), 'Zwykły zakres'),
      ],
      'week' => [
        for (final (key, name) in placeParts)
          item(box(colors.parts[key]!, 10, 10), name),
      ],
      _ => const <Widget>[],
    };
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(spacing: 14, runSpacing: 4, children: items),
    );
  }
}
