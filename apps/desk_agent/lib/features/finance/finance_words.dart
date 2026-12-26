import 'dart:math' as math;

/// The words and number formats of Finanse (Polish): personal-agent sends
/// keys and numbers only.

/// A number the Polish way: "12 345,67" (thousands by a no-break space).
String number(double v, [int digits = 2]) {
  if (!v.isFinite) return '–';
  final s = v.abs().toStringAsFixed(digits);
  final dot = s.indexOf('.');
  final whole = dot < 0 ? s : s.substring(0, dot);
  final b = StringBuffer();
  if (v < 0 && double.parse(s) != 0) b.write('−');
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write('\u00a0');
    b.write(whole[i]);
  }
  if (dot >= 0) b.write(',${s.substring(dot + 1)}');
  return b.toString();
}

/// The sign of [v] as shown to two places: none for what rounds to zero.
String _sign(double v) => switch ((v * 100).round()) {
  > 0 => '+',
  < 0 => '−',
  _ => '',
};

/// "12 345,67 zł".
String zl(double v) => '${number(v)}\u00a0zł';

/// "+1 234,50 zł", "−12,00 zł".
String signedZl(double v) => '${_sign(v)}${number(v.abs())}\u00a0zł';

/// "+1,25 %".
String pct(double v) =>
    v.isFinite ? '${_sign(v)}${number(v.abs())}\u00a0%' : '–';

/// Units: whole, or to four places when a fund sells fractions.
String units(double v) => number(v, v == v.roundToDouble() ? 0 : 4);

const _months = [
  'sty', 'lut', 'mar', 'kwi', 'maj', 'cze', //
  'lip', 'sie', 'wrz', 'paź', 'lis', 'gru',
];

/// "23 gru 2026".
String day(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// "23 gru".
String shortDay(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// "gru", and "sty 2026" in January.
String monthMark(DateTime d) =>
    d.month == 1 ? '${_months[0]} ${d.year}' : _months[d.month - 1];

/// An axis mark of an amount: "125 tys.", "500 zł".
String amountTick(double v) => v.abs() >= 1000
    ? '${number(v / 1000, v % 1000 == 0 ? 0 : 1)} tys.'
    : '${number(v, 0)} zł';

/// An axis mark of a change: "5 %".
String pctTick(double v) =>
    '${number(v, v == v.roundToDouble() ? 0 : 1)}\u00a0%';

/// Round marks from [low] to [high], four or five of them.
List<double> axisTicks(double low, double high) {
  if (high - low < 1e-9) {
    low -= 1;
    high += 1;
  }
  final rough = (high - low) / 4;
  final p = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  final step = [
    for (final m in const [1, 2, 2.5, 5, 10]) m * p,
  ].firstWhere((s) => s >= rough - 1e-9);
  final out = <double>[];
  for (var i = (low / step + 1e-9).floor(); ; i++) {
    out.add(double.parse((i * step).toStringAsFixed(6)));
    if (out.length > 1 && i * step >= high - 1e-9) return out;
  }
}
