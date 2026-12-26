import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

import 'package:desk_agent/features/charts/metric_words.dart';

void main() {
  test('numbers, hours and clock times are written the Polish way', () {
    expect(number(3745), '3\u00a0745');
    expect(number(-0.04, 1), '0,0');
    expect(number(-12.34, 1), '−12,3');
    expect(hoursText(6.9), '6 h 54 min');
    expect(minutesText(0.28), '17 min');
    // Hours from midnight: before it they are negative.
    expect(clockText(0.8), '00:48');
    expect(clockText(-0.5), '23:30');
    expect(metricUnits['steps']!.tick(2500), '2,5 tys.');
  });

  test('ticks are round and cover the range', () {
    expect(axisTicks(2.9, 10.2, 'hours'), [2, 4, 6, 8, 10, 12]);
    expect(axisTicks(0, 14.4, 'usd'), [0, 5, 10, 15]);
    expect(axisTicks(-7.6, 8.6, 'clock'), [-12, -6, 0, 6, 12]);
    expect(axisTicks(22, 22, 'celsius').length, greaterThan(1));
    for (final unit in ['hours', 'celsius']) {
      final t = axisTicks(19.7, 24.4, unit);
      expect(t.first, lessThanOrEqualTo(19.7));
      expect(t.last, greaterThanOrEqualTo(24.4));
    }
  });

  test('a headline says how it stands against usual', () {
    Metric m(double? value, double? usual, [String unit = 'hours']) => Metric(
      key: 'sleep',
      unit: unit,
      bucket: 'day',
      points: const [],
      headline: MetricHeadline(value: value, usual: usual),
    );
    expect(againstUsual(m(6.9, 7.18)), '17 min mniej niż zwykle');
    expect(againstUsual(m(0.8, 0.88, 'clock')), '5 min wcześniej niż zwykle');
    expect(againstUsual(m(7, 7.001)), 'jak zwykle');
    expect(againstUsual(m(7, null)), 'za mało dni, by znać Twoją normę');
    expect(againstUsual(m(null, 7)), 'za mało dni');
  });

  test('an attention of an unknown kind is left out', () {
    expect(
      attentionText(const MetricAttention(kind: 'later', subject: 'x')),
      isNull,
    );
    expect(
      attentionText(
        const MetricAttention(kind: 'battery_low', subject: 'x', level: 15),
      ),
      'ma 15% baterii',
    );
  });
}
