import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:desk_agent/features/finance/finance_words.dart';

/// The colours of Finanse: the same three as Wykresy, checked for colour
/// blindness on the card's surface in both themes. A colour belongs to an
/// account (Razem, IKE, IKZE), never to its rank.
class FinanceColors {
  const FinanceColors({
    required this.series,
    required this.reference,
    required this.grid,
    required this.label,
    required this.hover,
    required this.up,
    required this.down,
  });

  factory FinanceColors.of(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final dark = s.brightness == Brightness.dark;
    return FinanceColors(
      series: [
        Color(dark ? 0xFF338CED : 0xFF257DE0),
        Color(dark ? 0xFFE76624 : 0xFFF47230),
        Color(dark ? 0xFF00A888 : 0xFF00B894),
      ],
      reference: s.onSurfaceVariant,
      grid: s.outlineVariant.withValues(alpha: 0.5),
      label: s.onSurfaceVariant,
      hover: s.onSurface.withValues(alpha: 0.35),
      up: Color(dark ? 0xFF4CC38A : 0xFF1F8A55),
      down: Color(dark ? 0xFFF27878 : 0xFFC93A3A),
    );
  }

  final List<Color> series;

  /// What was paid in, or what an asset cost: a dashed step in a text ink.
  final Color reference;
  final Color grid;
  final Color label;
  final Color hover;

  /// Text of a gain and of a loss; always beside its sign.
  final Color up;
  final Color down;

  Color? of(double v) => switch ((v * 100).round()) {
    > 0 => up,
    < 0 => down,
    _ => null,
  };
}

/// One line: points by day, oldest first.
class FinanceSeries {
  const FinanceSeries({
    required this.name,
    required this.color,
    required this.points,
    this.dashed = false,
    this.step = false,
  });

  final String name;
  final Color color;
  final List<(DateTime, double)> points;

  /// A reference (paid in, cost): dashed, and level until it changes.
  final bool dashed;
  final bool step;
}

/// A line chart over time: one y-axis, months under it, and hovering a day
/// says its numbers ([tip]: the day's rows of label, value and colour).
/// [ends] names each line at its right end; [zero] keeps the zero line in.
class FinanceLineChart extends StatefulWidget {
  const FinanceLineChart({
    super.key,
    required this.series,
    required this.tick,
    required this.tip,
    required this.label,
    this.ends = false,
    this.zero = false,
    this.height = 210,
    this.head = day,
  });

  final List<FinanceSeries> series;

  /// The tip's first line for a point: its day, or a month for monthly
  /// points.
  final String Function(DateTime) head;
  final String Function(double) tick;
  final List<(String, String, Color?)> Function(DateTime day) tip;

  /// What the chart shows, for a screen reader.
  final String label;
  final bool ends;
  final bool zero;
  final double height;

  @override
  State<FinanceLineChart> createState() => _FinanceLineChartState();
}

class _FinanceLineChartState extends State<FinanceLineChart> {
  DateTime? _hover;

  static const _tipWidth = 240.0;

  @override
  void didUpdateWidget(FinanceLineChart old) {
    super.didUpdateWidget(old);
    if (old.series != widget.series) _hover = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = [
      for (final s in widget.series)
        if (s.points.isNotEmpty) s,
    ];
    if (all.isEmpty) {
      return SizedBox(
        height: 60,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Brak notowań w tym okresie.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    final colors = FinanceColors.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final style = theme.textTheme.labelSmall!;
    TextPainter text(String s, [Color? color]) => TextPainter(
      text: TextSpan(
        text: s,
        style: style.copyWith(color: color ?? colors.label),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();

    final values = [
      for (final s in all)
        for (final (_, v) in s.points) v,
      if (widget.zero) 0.0,
    ];
    final ticks = axisTicks(values.reduce(math.min), values.reduce(math.max));
    final marks = [for (final t in ticks) text(widget.tick(t))];
    final left = marks.map((t) => t.width).reduce(math.max) + 10;
    final names = widget.ends
        ? [for (final s in all) text(s.name, colors.label)]
        : const <TextPainter>[];
    final right = names.isEmpty
        ? 8.0
        : names.map((t) => t.width).reduce(math.max) + 10;
    final days = all.first.points.map((p) => p.$1).toList();
    final first = all.map((s) => s.points.first.$1).reduce(_min);
    final last = all.map((s) => s.points.last.$1).reduce(_max);

    return LayoutBuilder(
      builder: (context, box) {
        final scale = _Scale(
          size: Size(box.maxWidth, widget.height),
          left: left,
          right: right,
          bottom: marks.first.height + 8,
          first: first,
          last: last,
          low: ticks.first,
          high: ticks.last,
        );
        final hover = _hover;
        return Semantics(
          label: widget.label,
          image: true,
          child: MouseRegion(
            onHover: (e) {
              final d = scale.nearest(e.localPosition.dx, days);
              if (d != _hover) setState(() => _hover = d);
            },
            onExit: (_) => setState(() => _hover = null),
            child: SizedBox(
              height: widget.height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _Painter(
                        series: all,
                        scale: scale,
                        ticks: ticks,
                        marks: marks,
                        names: names,
                        text: text,
                        colors: colors,
                        hover: hover,
                      ),
                    ),
                  ),
                  if (hover != null)
                    Positioned(
                      top: 0,
                      left: scale.x(hover) > box.maxWidth / 2
                          ? math.max(0, scale.x(hover) - _tipWidth - 12)
                          : scale.x(hover) + 12,
                      width: _tipWidth,
                      child: IgnorePointer(
                        child: _Tip(
                          head: widget.head(hover),
                          rows: widget.tip(hover),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

DateTime _min(DateTime a, DateTime b) => a.isBefore(b) ? a : b;
DateTime _max(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

class _Scale {
  _Scale({
    required this.size,
    required this.left,
    required this.right,
    required this.bottom,
    required this.first,
    required this.last,
    required this.low,
    required this.high,
  });

  static const top = 8.0;

  final Size size;
  final double left;
  final double right;
  final double bottom;
  final DateTime first;
  final DateTime last;
  final double low;
  final double high;

  double get width => math.max(1, size.width - left - right);
  double get height => math.max(1, size.height - top - bottom);
  int get _span => math.max(1, last.difference(first).inHours);

  double x(DateTime d) => left + width * d.difference(first).inHours / _span;
  double y(double v) => top + height * (1 - (v - low) / (high - low));

  /// The day of [days] nearest to [dx]; null outside the plot.
  DateTime? nearest(double dx, List<DateTime> days) {
    if (dx < left - 4 || dx > left + width + 4 || days.isEmpty) return null;
    var best = days.first;
    for (final d in days) {
      if ((x(d) - dx).abs() < (x(best) - dx).abs()) best = d;
    }
    return best;
  }
}

class _Painter extends CustomPainter {
  _Painter({
    required this.series,
    required this.scale,
    required this.ticks,
    required this.marks,
    required this.names,
    required this.text,
    required this.colors,
    required this.hover,
  });

  final List<FinanceSeries> series;
  final _Scale scale;
  final List<double> ticks;
  final List<TextPainter> marks;
  final List<TextPainter> names;
  final TextPainter Function(String, [Color?]) text;
  final FinanceColors colors;
  final DateTime? hover;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    final right = scale.left + scale.width;
    for (final (i, t) in ticks.indexed) {
      final y = scale.y(t);
      canvas.drawLine(
        Offset(scale.left, y),
        Offset(right, y),
        t == 0 && ticks.first < 0
            ? (Paint()
                ..color = colors.label
                ..strokeWidth = 1)
            : grid,
      );
      marks[i].paint(
        canvas,
        Offset(scale.left - marks[i].width - 6, y - marks[i].height / 2),
      );
    }
    _months(canvas);
    final h = hover;
    if (h != null) {
      final x = scale.x(h);
      canvas.drawLine(
        Offset(x, _Scale.top),
        Offset(x, _Scale.top + scale.height),
        Paint()
          ..color = colors.hover
          ..strokeWidth = 1,
      );
    }
    for (final s in series) {
      _line(canvas, s);
    }
    _ends(canvas);
  }

  /// A mark at each month's 1st, or each week's Monday over a short range;
  /// none closer than its width to the one before.
  void _months(Canvas canvas) {
    final short = scale.last.difference(scale.first).inDays < 60;
    var d = short
        ? DateTime(scale.first.year, scale.first.month, scale.first.day)
        : DateTime(scale.first.year, scale.first.month + 1);
    if (short) d = DateTime(d.year, d.month, d.day + (8 - d.weekday) % 7);
    var lastEnd = -1e9;
    final bottom = scale.size.height;
    while (!d.isAfter(scale.last)) {
      final t = text(short ? shortDay(d) : monthMark(d));
      final x = scale.x(d) - t.width / 2;
      if (x > lastEnd + 8 && x + t.width <= scale.size.width) {
        t.paint(canvas, Offset(math.max(0, x), bottom - t.height));
        lastEnd = x + t.width;
      }
      d = short
          ? DateTime(d.year, d.month, d.day + 7)
          : DateTime(d.year, d.month + 1);
    }
  }

  void _line(Canvas canvas, FinanceSeries s) {
    final paint = Paint()
      ..color = s.color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    for (final (i, (d, v)) in s.points.indexed) {
      final p = Offset(scale.x(d), scale.y(v));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        if (s.step) path.lineTo(p.dx, scale.y(s.points[i - 1].$2));
        path.lineTo(p.dx, p.dy);
      }
    }
    if (!s.dashed) {
      canvas.drawPath(path, paint);
      return;
    }
    paint
      ..color = colors.reference
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 9) {
        canvas.drawPath(metric.extractPath(at, at + 5), paint);
      }
    }
  }

  /// Each line's name at its right end, pushed apart so none overlap.
  void _ends(Canvas canvas) {
    if (names.isEmpty) return;
    final h = names.first.height;
    final at = [
      for (final (i, s) in series.indexed) (i, scale.y(s.points.last.$2)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final ys = [for (final (_, y) in at) y - h / 2];
    for (var i = 1; i < ys.length; i++) {
      ys[i] = math.max(ys[i], ys[i - 1] + h);
    }
    final x = scale.left + scale.width + 6;
    for (final (k, (i, _)) in at.indexed) {
      canvas.drawRect(
        Rect.fromLTWH(x - 4, ys[k] + h / 2 - 1, 3, 2),
        Paint()..color = series[i].color,
      );
      names[i].paint(canvas, Offset(x, ys[k]));
    }
  }

  @override
  bool shouldRepaint(_Painter old) =>
      old.series != series ||
      old.hover != hover ||
      old.scale.size != scale.size;
}

class _Tip extends StatelessWidget {
  const _Tip({required this.head, required this.rows});

  final String head;
  final List<(String, String, Color?)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onInverseSurface,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(head, style: style?.copyWith(fontWeight: FontWeight.w600)),
            for (final (label, value, color) in rows)
              Row(
                children: [
                  if (color != null) ...[
                    Container(width: 8, height: 8, color: color),
                    const SizedBox(width: 6),
                  ],
                  Expanded(child: Text(label, style: style)),
                  Text(value, style: style),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal bars from a zero line, one per row, the label on the left and
/// the value beside its bar; tapping a row calls [onTap] with its key.
class FinanceBars extends StatelessWidget {
  const FinanceBars({super.key, required this.rows, this.selected, this.onTap});

  /// Key, label, value in %.
  final List<(String, String, double)> rows;
  final String? selected;
  final void Function(String key)? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final most = rows.fold<double>(1, (m, r) => math.max(m, r.$3.abs()));
    final negative = rows.any((r) => r.$3 < 0);
    return Column(
      children: [
        for (final (key, label, v) in rows)
          InkWell(
            key: Key('bar-$key'),
            onTap: onTap == null ? null : () => onTap!(key),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: key == selected ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final zero = negative ? box.maxWidth * 0.25 : 0.0;
                        final room = box.maxWidth - zero - 80;
                        final w = math.max(2.0, room * v.abs() / most);
                        return SizedBox(
                          height: 18,
                          child: Stack(
                            children: [
                              Positioned(
                                left: v < 0 ? zero - w : zero,
                                width: w,
                                top: 2,
                                bottom: 2,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: key == selected
                                        ? colors.series[0]
                                        : colors.series[0].withValues(
                                            alpha: 0.45,
                                          ),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: v < 0 ? zero + 6 : zero + w + 6,
                                top: 0,
                                child: Text(
                                  pct(v),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One month of [FinanceMonthBars].
class MonthBar {
  const MonthBar({
    required this.month,
    required this.income,
    required this.expenses,
  });

  final DateTime month;
  final double income;
  final double expenses;
}

/// Income and expenses month by month: two columns a month from a common
/// base, the month under them, and hovering a month says its numbers.
class FinanceMonthBars extends StatelessWidget {
  const FinanceMonthBars({
    super.key,
    required this.months,
    this.selected,
    this.height = 170,
  });

  final List<MonthBar> months;

  /// The month shown elsewhere, marked under its columns.
  final DateTime? selected;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final income = colors.series[0];
    final expenses = colors.series[1];
    final most = months.fold<double>(
      0,
      (m, b) => math.max(m, math.max(b.income, b.expenses)),
    );
    final style = theme.textTheme.labelSmall?.copyWith(color: colors.label);
    Widget legend(Color c, String s) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, color: c),
        const SizedBox(width: 4),
        Text(s, style: style),
      ],
    );
    return Semantics(
      label: 'Wpływy i wydatki w ostatnich miesiącach',
      image: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              legend(income, 'Wpływy'),
              const SizedBox(width: 12),
              legend(expenses, 'Wydatki'),
              const Spacer(),
              if (most > 0) Text('najwyżej ${amountTick(most)}', style: style),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final b in months)
                  Expanded(
                    child: Tooltip(
                      message:
                          '${monthMark(b.month)} ${b.month.year}\n'
                          'wpływy ${zl(b.income)}\n'
                          'wydatki ${zl(b.expenses)}\n'
                          'nadwyżka ${signedZl(b.income - b.expenses)}',
                      child: Column(
                        children: [
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (final (v, c) in [
                                  (b.income, income),
                                  (b.expenses, expenses),
                                ])
                                  Flexible(
                                    child: FractionallySizedBox(
                                      heightFactor: most > 0
                                          ? math.max(0.005, v / most)
                                          : 0.005,
                                      child: Container(
                                        constraints: const BoxConstraints(
                                          maxWidth: 14,
                                        ),
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(3),
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Container(height: 1, color: colors.grid),
                          const SizedBox(height: 4),
                          Text(
                            monthMark(b.month),
                            style: style?.copyWith(
                              fontWeight: b.month == selected
                                  ? FontWeight.w700
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A bar filled to [pct] of its width (0–100, more shows full), red when
/// [over].
class FinanceFill extends StatelessWidget {
  const FinanceFill({super.key, required this.pct, this.over = false});

  final double pct;
  final bool over;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: (pct / 100).clamp(0, 1).toDouble(),
        minHeight: 8,
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
        color: over ? colors.down : colors.series[2],
      ),
    );
  }
}
