/// The owner's metrics as personal-agent serves them (ADR-API-149/150 there):
/// series to draw, with keys and numbers only. The words are the app's.
library;

import 'dart:math' as math;

double? _num(Object? v) => v is num ? v.toDouble() : null;

Map<String, double> _parts(Object? v) => {
  if (v is Map)
    for (final e in v.entries)
      if (e.value is num) '${e.key}': (e.value as num).toDouble(),
};

/// [parts] with the hours [asleep] taken out of the places they were slept at
/// and put together under `sleep`.
Map<String, double> awakeParts(
  Map<String, double> parts,
  Map<String, double> asleep,
) => {
  'sleep': [
    for (final k in parts.keys) asleep[k] ?? 0.0,
  ].fold(0, (a, b) => a + b),
  for (final MapEntry(:key, :value) in parts.entries)
    key: math.max(0, value - (asleep[key] ?? 0)),
};

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) of) => [
  if (v is List)
    for (final e in v)
      if (e is Map<String, dynamic>) of(e),
];

/// One point of a series: a day, a week (its Monday) or a month (its 1st).
class MetricPoint {
  const MetricPoint({
    required this.at,
    this.value,
    this.low,
    this.high,
    this.trend,
    this.partial = false,
    this.parts = const {},
    this.asleep = const {},
    this.unpriced = 0,
  });

  factory MetricPoint.fromMap(Map<String, dynamic> m) => MetricPoint(
    at: _day(m['at'] as String),
    value: _num(m['value']),
    low: _num(m['low']),
    high: _num(m['high']),
    trend: _num(m['trend']),
    partial: m['partial'] == true,
    parts: _parts(m['parts']),
    asleep: _parts(m['asleep']),
    unpriced: (m['unpriced'] as num?)?.toInt() ?? 0,
  );

  /// Local midnight of the point's first day.
  final DateTime at;

  /// Null when not known; never zero in its place.
  final double? value;
  final double? low;
  final double? high;

  /// The mean of the seven days ending here.
  final double? trend;

  /// Still growing (today), or not whole.
  final bool partial;

  /// Of a week: hours by place.
  final Map<String, double> parts;

  /// How much of each of the [parts] was slept.
  final Map<String, double> asleep;

  /// Of a month: model calls with no known price.
  final int unpriced;
}

/// `YYYY-MM-DD` or `YYYY-MM` as a local day.
DateTime _day(String s) => DateTime.parse(s.length == 7 ? '$s-01' : s);

/// The last 30 whole days against the year before them.
class MetricHeadline {
  const MetricHeadline({
    this.value,
    this.usual,
    this.spread,
    this.usualSpread,
    this.parts = const {},
  });

  factory MetricHeadline.fromMap(Map<String, dynamic> m) => MetricHeadline(
    value: _num(m['value']),
    usual: _num(m['usual']),
    spread: _num(m['spread']),
    usualSpread: _num(m['usual_spread']),
    parts: _parts(m['parts']),
  );

  final double? value;
  final double? usual;
  final double? spread;
  final double? usualSpread;
  final Map<String, double> parts;
}

class Metric {
  const Metric({
    required this.key,
    required this.unit,
    required this.bucket,
    required this.points,
    this.headline = const MetricHeadline(),
    this.usualLow,
    this.usualHigh,
  });

  factory Metric.fromMap(Map<String, dynamic> m) {
    final headline = m['headline'];
    final range = m['usual_range'];
    return Metric(
      key: m['key'] as String,
      unit: m['unit'] as String,
      bucket: m['bucket'] as String,
      points: _list(m['points'], MetricPoint.fromMap),
      headline: headline is Map<String, dynamic>
          ? MetricHeadline.fromMap(headline)
          : const MetricHeadline(),
      usualLow: range is Map ? _num(range['low']) : null,
      usualHigh: range is Map ? _num(range['high']) : null,
    );
  }

  final String key;
  final String unit;

  /// `day`, `week` or `month`.
  final String bucket;
  final List<MetricPoint> points;
  final MetricHeadline headline;

  /// The middle half of the days before; both null when too few.
  final double? usualLow;
  final double? usualHigh;
}

/// Something that stopped or runs low: a source of numbers, or a device of
/// the house.
class MetricAttention {
  const MetricAttention({
    required this.kind,
    required this.subject,
    this.name = '',
    this.since,
    this.level,
    this.mutable = false,
  });

  factory MetricAttention.fromMap(Map<String, dynamic> m) => MetricAttention(
    kind: m['kind'] as String,
    subject: m['subject'] as String,
    name: m['name'] as String? ?? '',
    since: DateTime.tryParse(m['since'] as String? ?? ''),
    level: _num(m['level']),
    mutable: m['mutable'] == true,
  );

  final String kind;
  final String subject;
  final String name;
  final DateTime? since;

  /// A battery's charge, percent.
  final double? level;
  final bool mutable;
}

/// A device the owner muted.
class MutedDevice {
  const MutedDevice({required this.subject, required this.name});

  factory MutedDevice.fromMap(Map<String, dynamic> m) => MutedDevice(
    subject: m['subject'] as String,
    name: m['name'] as String? ?? m['subject'] as String,
  );

  final String subject;
  final String name;
}

class MetricsReport {
  const MetricsReport({
    required this.asOf,
    required this.metrics,
    this.attention = const [],
    this.muted = const [],
  });

  factory MetricsReport.fromMap(Map<String, dynamic> m) => MetricsReport(
    asOf: _day(m['as_of'] as String),
    metrics: _list(m['metrics'], Metric.fromMap),
    attention: _list(m['attention'], MetricAttention.fromMap),
    muted: _list(m['muted'], MutedDevice.fromMap),
  );

  /// Today in the owner's zone.
  final DateTime asOf;
  final List<Metric> metrics;
  final List<MetricAttention> attention;
  final List<MutedDevice> muted;
}

/// One number of one day.
class DayNumber {
  const DayNumber({required this.key, required this.unit, required this.value});

  factory DayNumber.fromMap(Map<String, dynamic> m) => DayNumber(
    key: m['key'] as String,
    unit: m['unit'] as String,
    value: (m['value'] as num).toDouble(),
  );

  final String key;
  final String unit;
  final double value;
}

/// A position of the day's track.
class TrackPoint {
  const TrackPoint({
    required this.at,
    required this.latitude,
    required this.longitude,
    this.place = '',
  });

  factory TrackPoint.fromMap(Map<String, dynamic> m) => TrackPoint(
    at: m['at'] as String? ?? '',
    latitude: (m['lat'] as num).toDouble(),
    longitude: (m['lon'] as num).toDouble(),
    place: m['place'] as String? ?? '',
  );

  /// `HH:MM`.
  final String at;
  final double latitude;
  final double longitude;
  final String place;
}

class MetricsDay {
  const MetricsDay({
    required this.day,
    this.partial = false,
    this.numbers = const [],
    this.hours,
    this.asleep = const {},
    this.places = const [],
    this.track = const [],
  });

  factory MetricsDay.fromMap(Map<String, dynamic> m) => MetricsDay(
    day: _day(m['day'] as String),
    partial: m['partial'] == true,
    numbers: _list(m['numbers'], DayNumber.fromMap),
    hours: m['hours'] is Map ? _parts(m['hours']) : null,
    asleep: _parts(m['asleep']),
    places: _list(
      m['places'],
      (p) => (
        name: p['name'] as String? ?? '',
        hours: _num(p['hours']) ?? 0,
      ),
    ),
    track: _list(m['track'], TrackPoint.fromMap),
  );

  final DateTime day;
  final bool partial;
  final List<DayNumber> numbers;

  /// Hours by place; null when the log holds nothing of the day.
  final Map<String, double>? hours;

  /// How much of each of the [hours] was slept.
  final Map<String, double> asleep;
  final List<({String name, double hours})> places;
  final List<TrackPoint> track;
}

class MetricsException implements Exception {
  MetricsException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Reads the metrics; the only write is muting a device.
abstract interface class MetricsRepository {
  Future<MetricsReport> report(int days);
  Future<MetricsDay> day(DateTime day);
  Future<void> setMuted(String subject, {required bool muted});
}
