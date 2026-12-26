import 'dart:math' as math;

import 'package:pa_core/features/metrics/domain/metrics.dart';

/// The words and the number formats of the metrics (Polish): personal-agent
/// sends keys and numbers only.

/// What a metric is called, and the question its chart answers. A metric with
/// no name here is not shown.
const Map<String, (String, String)> metricNames = {
  'sleep': ('Sen', 'Czy śpię dość?'),
  'fall_asleep': ('Zasypianie', 'Czy mam stały rytm?'),
  'body_battery': ('Body Battery, najwyższe', 'Czy się regeneruję?'),
  'steps': ('Kroki', 'Czy się ruszam?'),
  'active_kcal': ('Kalorie aktywne', 'Ile mam wysiłku?'),
  'hours': ('Sen i godziny w miejscach', 'Gdzie spędzam czas?'),
  'home_temperature': ('Temperatura w domu', 'Czy w domu jest ciepło?'),
  'home_humidity': ('Wilgotność w domu', 'Czy powietrze jest suche?'),
  'model_cost': ('Koszt modeli', 'Ile kosztuje PA?'),
};

/// The parts of a week, in the order drawn from the bottom; sleep is taken out
/// of the place it was slept at ([awakeParts]).
const List<(String, String)> placeParts = [
  ('sleep', 'Sen'),
  ('home', 'Dom'),
  ('office', 'Biuro'),
  ('elsewhere', 'Gdzie indziej'),
  ('unknown', 'Nie wiadomo'),
];

/// Whether this app can show [m].
bool isShown(Metric m) =>
    metricNames.containsKey(m.key) &&
    metricUnits.containsKey(m.unit) &&
    const {'day', 'week', 'month'}.contains(m.bucket);

/// A number the Polish way: "3 745", "22,5" (thousands by a no-break space).
String number(double v, [int digits = 0]) {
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

String _two(int n) => n.toString().padLeft(2, '0');

/// Hours as "6 h 54 min".
String hoursText(double h) {
  final m = (h * 60).round();
  return '${m ~/ 60} h ${_two(m % 60)} min';
}

/// A difference in hours: minutes under an hour.
String minutesText(double h) {
  final m = (h * 60).round();
  return m < 60 ? '$m min' : hoursText(h);
}

/// Hours from midnight, negative before it, as "00:48".
String clockText(double h) {
  final m = (h * 60).round() % 1440;
  return '${_two(m ~/ 60)}:${_two(m % 60)}';
}

/// How a unit is written: a value, a difference, a tick of the axis, and what
/// more and less of it are called.
class MetricUnit {
  const MetricUnit({
    required this.value,
    required this.diff,
    required this.tick,
    this.more = 'więcej',
    this.less = 'mniej',
  });

  final String Function(double) value;
  final String Function(double) diff;
  final String Function(double) tick;
  final String more;
  final String less;
}

int _digits(double v) => v == v.roundToDouble() ? 0 : 1;

final Map<String, MetricUnit> metricUnits = {
  'hours': MetricUnit(
    value: hoursText,
    diff: minutesText,
    tick: (v) => '${number(v, _digits(v))} h',
  ),
  'clock': const MetricUnit(
    value: clockText,
    diff: minutesText,
    tick: clockText,
    more: 'później',
    less: 'wcześniej',
  ),
  'score': const MetricUnit(value: number, diff: number, tick: number),
  'steps': MetricUnit(
    value: number,
    diff: number,
    tick: (v) => v >= 1000
        ? '${number(v / 1000, _digits(v / 1000))} tys.'
        : number(v),
  ),
  'kcal': MetricUnit(
    value: (v) => '${number(v)} kcal',
    diff: (v) => '${number(v)} kcal',
    tick: number,
  ),
  'celsius': MetricUnit(
    value: (v) => '${number(v, 1)} °C',
    diff: (v) => '${number(v, 1)} °C',
    tick: (v) => '${number(v, _digits(v))}°',
    more: 'cieplej',
    less: 'chłodniej',
  ),
  'percent': MetricUnit(
    value: (v) => '${number(v)}%',
    diff: (v) => '${number(v)} pkt proc.',
    tick: (v) => '${number(v)}%',
  ),
  'usd': MetricUnit(
    value: (v) => '${number(v, 2)} \$',
    diff: (v) => '${number(v, 2)} \$',
    tick: (v) => '${number(v, _digits(v))} \$',
  ),
};

const _months = [
  'sty', 'lut', 'mar', 'kwi', 'maj', 'cze', //
  'lip', 'sie', 'wrz', 'paź', 'lis', 'gru',
];
const _weekdays = ['pon', 'wt', 'śr', 'czw', 'pt', 'sob', 'ndz'];

/// "8 gru".
String shortDay(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// "wt, 8 gru 2026".
String fullDay(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${shortDay(d)} ${d.year}';

/// "gru", and "gru 2026" with [year].
String monthName(DateTime d, {bool year = false}) =>
    year ? '${_months[d.month - 1]} ${d.year}' : _months[d.month - 1];

/// The headline's second line: how it stands against the owner's usual.
String againstUsual(Metric m) {
  final value = m.headline.value;
  final usual = m.headline.usual;
  if (value == null) return 'za mało dni';
  if (usual == null) return 'za mało dni, by znać Twoją normę';
  final u = metricUnits[m.unit]!;
  final d = value - usual;
  final said = u.diff(d.abs());
  if (said == u.diff(0)) return 'jak zwykle';
  return '$said ${d > 0 ? u.more : u.less} niż zwykle';
}

/// The line under a chart's title.
String aboutMetric(Metric m) {
  final u = metricUnits[m.unit]!;
  final h = m.headline;
  final spread = h.spread;
  if (m.key == 'fall_asleep' && spread != null) {
    final usual = h.usualSpread;
    return 'Połowa nocy mieści się w ${minutesText(spread)} od środkowej'
        '${usual == null ? '' : ', zwykle w ${minutesText(usual)}'}.';
  }
  if (m.bucket == 'week') {
    return 'Tygodniami, z położenia telefonu i snu z zegarka. Sen jest odjęty '
        'od miejsca, w którym spałeś. Dom i biuro to miejsca z tagami Home '
        'i Praca.';
  }
  if (m.bucket == 'month') {
    final n = m.points.fold(0, (sum, p) => sum + p.unpriced);
    return 'Miesiącami, według cennika.'
        '${n == 0 ? '' : ' Wywołania bez znanej ceny, niewliczone: $n.'}';
  }
  final low = m.usualLow, high = m.usualHigh;
  return low == null || high == null
      ? 'Za mało dni, by znać Twoją normę.'
      : 'Zwykle od ${u.value(low)} do ${u.value(high)}.';
}

/// What needs attention, after its name.
String? attentionText(MetricAttention a) {
  final since = a.since;
  final level = a.level;
  return switch (a.kind) {
    'source_silent' || 'device_silent' =>
      since == null ? 'milczy' : 'milczy od ${fullDay(since)}',
    'sensor_frozen' => since == null
        ? 'podaje wciąż te same liczby'
        : 'podaje te same liczby od ${fullDay(since)}',
    'battery_low' =>
      level == null ? 'ma słabą baterię' : 'ma ${number(level)}% baterii',
    _ => null,
  };
}

String attentionName(MetricAttention a) => switch (a.subject) {
  'garmin' => 'Garmin',
  'location' => 'Położenie telefonu',
  'home_assistant' => 'Home Assistant',
  _ => a.name.isEmpty ? a.subject : a.name,
};

/// Round ticks that cover [low] to [high], about four steps of them.
List<double> axisTicks(double low, double high, String unit) {
  final span = high - low;
  final rough = span <= 0 ? 1.0 : span / 4;
  final p = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  final steps = unit == 'hours' || unit == 'clock'
      ? const [.25, .5, 1.0, 2.0, 3.0, 6.0, 12.0, 24.0, 48.0]
      : [for (final m in const [1, 2, 2.5, 5, 10]) m * p];
  final step = steps.firstWhere(
    (s) => s >= rough - 1e-9,
    orElse: () => steps.last,
  );
  final out = <double>[];
  for (var i = (low / step + 1e-9).floor(); ; i++) {
    out.add(double.parse((i * step).toStringAsFixed(6)));
    if (out.length > 1 && i * step >= high - 1e-9) return out;
  }
}
