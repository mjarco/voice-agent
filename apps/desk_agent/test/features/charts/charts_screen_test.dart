import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/features/charts/charts_providers.dart';
import 'package:desk_agent/features/charts/charts_screen.dart';

final _today = DateTime(2026, 12, 26);

class FakeMetrics implements MetricsRepository {
  /// Leaves out the main metric.
  bool onlyRare = false;
  final ranges = <int>[];
  final days = <DateTime>[];
  final mutes = <(String, bool)>[];
  final muted = <String>{};
  Object? error;

  @override
  Future<MetricsReport> report(int days) async {
    ranges.add(days);
    if (error != null) throw error!;
    return MetricsReport(
      asOf: _today,
      attention: [
        const MetricAttention(kind: 'source_silent', subject: 'garmin'),
        const MetricAttention(kind: 'brand_new', subject: 'x', name: 'Nowe'),
        if (!muted.contains('sw'))
          MetricAttention(
            kind: 'device_silent',
            subject: 'sw',
            name: 'Przełącznik',
            since: DateTime(2026, 12, 2),
            mutable: true,
          ),
      ],
      muted: [
        if (muted.contains('sw'))
          const MutedDevice(subject: 'sw', name: 'Przełącznik'),
      ],
      metrics: [
        if (!onlyRare) Metric(
          key: 'steps',
          unit: 'steps',
          bucket: 'day',
          headline: const MetricHeadline(value: 3745, usual: 5317),
          usualLow: 3646,
          usualHigh: 6332,
          points: [
            for (var i = days - 1; i >= 0; i--)
              MetricPoint(
                at: DateTime(2026, 12, 26 - i),
                value: i == 3 ? null : 4000.0 + i,
                trend: 4000,
                partial: i == 0,
              ),
          ],
        ),
        Metric(
          key: 'hours',
          unit: 'hours',
          bucket: 'week',
          headline: const MetricHeadline(
            parts: {'home': 143, 'office': 11, 'elsewhere': 14, 'unknown': 0},
          ),
          points: [
            MetricPoint(
              at: DateTime(2026, 12, 14),
              parts: const {'home': 150, 'office': 8, 'elsewhere': 10},
              asleep: const {'home': 45, 'elsewhere': 4},
            ),
          ],
        ),
        Metric(
          key: 'model_cost',
          unit: 'usd',
          bucket: 'month',
          headline: const MetricHeadline(value: 2.08, usual: 9.55),
          points: [
            MetricPoint(at: DateTime(2026, 11), value: 14.37),
            MetricPoint(
              at: DateTime(2026, 12),
              value: 2.07,
              partial: true,
              unpriced: 3,
            ),
          ],
        ),
        const Metric(
          key: 'from_the_future',
          unit: 'parsec',
          bucket: 'day',
          points: [],
        ),
        const Metric(
          key: 'home_humidity',
          unit: 'percent',
          bucket: 'day',
          points: [],
        ),
      ],
    );
  }

  @override
  Future<MetricsDay> day(DateTime day) async {
    days.add(day);
    return MetricsDay(
      day: day,
      numbers: const [
        DayNumber(key: 'steps', unit: 'steps', value: 4180),
        DayNumber(key: 'model_cost', unit: 'usd', value: 0.23),
      ],
      hours: const {'home': 22.33, 'elsewhere': 1.67},
      asleep: const {'home': 7.33},
      places: const [
        (name: 'Dom', hours: 22.33),
        (name: 'Chwila', hours: 0.02),
      ],
      track: day.day == 25
          ? const [
              TrackPoint(at: '10:00', latitude: 52.1, longitude: 20.6),
              TrackPoint(at: '10:10', latitude: 52.2, longitude: 20.9),
            ]
          : const [],
    );
  }

  @override
  Future<void> setMuted(String subject, {required bool muted}) async {
    mutes.add((subject, muted));
    muted ? this.muted.add(subject) : this.muted.remove(subject);
  }
}

class _Configured implements DeskConfigService {
  @override
  Future<DeskConfig> load() async =>
      const DeskConfig(apiBaseUrl: 'http://test/api/v1');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

Future<FakeMetrics> _pump(WidgetTester tester, {FakeMetrics? fake}) async {
  tester.view.physicalSize = const Size(1100, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = fake ?? FakeMetrics();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        deskConfigServiceProvider.overrideWithValue(_Configured()),
        metricsRepositoryProvider.overrideWithValue(repo),
        chartsMapTilesProvider.overrideWithValue(false),
      ],
      child: const MaterialApp(home: Scaffold(body: ChartsScreen())),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

/// The rarer charts and the table stand under a fold.
Future<void> _openRest(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('fold-charts-rest')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('headlines, charts and yesterday; a metric the app does not '
      'know is left out', (tester) async {
    final repo = await _pump(tester);
    expect(repo.ranges, [90]);
    // The tile says how it stands against the usual range.
    expect(find.text('3\u00a0745 · w normie'), findsOneWidget);
    expect(find.byKey(const Key('chart-hours')), findsNothing);
    await _openRest(tester);
    expect(find.text('3\u00a0745'), findsOneWidget);
    expect(find.textContaining('1\u00a0572 mniej niż zwykle'), findsOneWidget);
    expect(find.text('25 h'), findsOneWidget);
    expect(find.textContaining('niewliczone: 3'), findsOneWidget);
    expect(find.byKey(const Key('chart-from_the_future')), findsNothing);
    expect(find.text('Brak danych w tym okresie.'), findsOneWidget);
    // Yesterday, with its map; a place of a minute is not listed.
    expect(repo.days, [DateTime(2026, 12, 25)]);
    expect(find.text('pt, 25 gru 2026'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('Chwila'), findsNothing);
    expect(find.textContaining('Od północy do północy: Sen 7 h 20 min · Dom 15 h'), findsOneWidget);
    // The cost's usual is a day's share of 30.
    expect(find.text('0,32 \$'), findsOneWidget);
  });

  testWidgets('with no main metric nothing is folded: the cards say their '
      'numbers', (tester) async {
    await _pump(tester, fake: FakeMetrics()..onlyRare = true);
    expect(find.byKey(const Key('chart-model_cost')), findsOneWidget);
    expect(find.text('2,08 \$'), findsOneWidget);
    expect(find.textContaining('mniej niż zwykle'), findsOneWidget);
  });

  testWidgets('hovering a chart says the day, clicking opens it', (
    tester,
  ) async {
    final repo = await _pump(tester);
    final chart = tester.getRect(find.byKey(const Key('chart-steps')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    // The last slot is today.
    await mouse.moveTo(Offset(chart.right - 8, chart.center.dy));
    await tester.pump();
    expect(find.text('4\u00a0000, jak dotąd'), findsOneWidget);
    expect(find.text('Średnia z 7 dni: 4\u00a0000'), findsOneWidget);

    await tester.tapAt(Offset(chart.right - 8, chart.center.dy));
    await tester.pumpAndSettle();
    expect(repo.days.last, _today);
    expect(find.text('sob, 26 gru 2026, jak dotąd'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('two fingers on a trackpad scroll the page over the map, a '
      'mouse drag moves the map', (tester) async {
    await _pump(tester);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    final map = find.byType(FlutterMap);
    await tester.ensureVisible(map);
    await tester.pumpAndSettle();
    final position = Scrollable.of(tester.element(map)).position;
    LatLng centre() =>
        MapCamera.of(tester.element(find.byType(CircleLayer))).center;
    final offset = position.pixels;
    final before = centre();

    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await trackpad.panZoomStart(tester.getCenter(map));
    for (var i = 1; i <= 20; i++) {
      await trackpad.panZoomUpdate(
        tester.getCenter(map),
        pan: Offset(0, 10.0 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await trackpad.panZoomEnd();
    await tester.pumpAndSettle();
    expect(position.pixels, lessThan(offset - 100));
    expect(centre(), before);

    await tester.ensureVisible(map);
    await tester.pumpAndSettle();
    await tester.drag(map, const Offset(60, 60), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(centre(), isNot(before));
  });

  testWidgets('another range is read again', (tester) async {
    final repo = await _pump(tester);
    await tester.tap(find.text('Rok'));
    await tester.pumpAndSettle();
    expect(repo.ranges, [90, 365]);
  });

  testWidgets('a device is muted and comes back; a source cannot be muted, '
      'an unknown kind is not shown', (tester) async {
    final repo = await _pump(tester);
    expect(find.text('Garmin milczy'), findsOneWidget);
    expect(find.textContaining('Nowe'), findsNothing);
    expect(find.text('Wycisz'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mute-sw')));
    await tester.pumpAndSettle();
    expect(find.text('Przełącznik milczy od śr, 2 gru 2026'), findsNothing);
    await tester.tap(find.text('Wyciszone: 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unmute-sw')));
    await tester.pumpAndSettle();
    expect(repo.mutes, [('sw', true), ('sw', false)]);
    expect(find.text('Przełącznik milczy od śr, 2 gru 2026'), findsOneWidget);
  });

  testWidgets('the table holds every number, built only when opened', (
    tester,
  ) async {
    await _pump(tester);
    await _openRest(tester);
    expect(find.text('Tydzień od'), findsNothing);
    await tester.tap(find.byKey(const Key('charts-table')));
    await tester.pumpAndSettle();
    expect(find.text('Tydzień od'), findsOneWidget);
    expect(find.text('14,37 \$'), findsOneWidget);
    // 49 hours slept, taken out of home and of elsewhere.
    for (final hours in [
      '49 h 00 min',
      '105 h 00 min',
      '8 h 00 min',
      '6 h 00 min',
    ]) {
      expect(find.text(hours), findsOneWidget);
    }
  });

  testWidgets('an error is said, with a retry', (tester) async {
    final repo = FakeMetrics()..error = MetricsException('Brak wykresów.');
    await _pump(tester, fake: repo);
    expect(find.text('Brak wykresów.'), findsOneWidget);
    repo.error = null;
    await tester.tap(find.text('Spróbuj ponownie'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chart-steps')), findsOneWidget);
  });
}
