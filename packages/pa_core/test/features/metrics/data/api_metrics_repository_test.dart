import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/metrics/data/api_metrics_repository.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient(this.next) : super(baseUrl: 'https://test.com/api/v1');

  ApiResult next;
  final calls = <(String, String, Map<String, dynamic>?)>[];

  @override
  Future<ApiResult> request(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add((method, path, queryParameters));
    return next;
  }
}

void main() {
  test('the report: null stays null, a month is its first day', () async {
    final api = _StubApiClient(
      const ApiSuccess(
        body: '{"data":{"as_of":"2026-12-26","days":90,'
            '"attention":[{"kind":"battery_low","subject":"b","name":"B","level":15,"mutable":true},'
            '{"kind":"device_silent","subject":"r","name":"R"}],'
            '"muted":[{"subject":"m","name":"M"}],'
            '"metrics":[{"key":"home_temperature","unit":"celsius","bucket":"day",'
            '"headline":{"value":22,"usual":null},"usual_range":null,'
            '"points":[{"at":"2026-12-25","value":null},{"at":"2026-12-26","value":22.5,"low":22,"high":23,"partial":true}]},'
            '{"key":"model_cost","unit":"usd","bucket":"month","headline":{},"points":[{"at":"2026-12","value":2,"unpriced":3}]},'
            '{"key":"hours","unit":"hours","bucket":"week","headline":{"parts":{"home":100}},'
            '"points":[{"at":"2026-12-21","value":null,"parts":{"home":100.5},"asleep":{"home":40.5,"unknown":2}}]}]}}',
      ),
    );
    final r = await ApiMetricsRepository(api).report(90);
    final (method, path, query) = api.calls.single;
    expect((method, path), ('GET', '/metrics'));
    expect(query, {'days': 90});
    expect(r.attention.first.level, 15);
    expect(r.attention.last.since, isNull);
    expect(r.muted.single.name, 'M');
    final [home, cost, hours] = r.metrics;
    expect(home.points.first.value, isNull);
    expect(home.points.last.high, 23);
    expect(home.points.last.partial, isTrue);
    expect((home.headline.usual, home.usualLow), (null, null));
    expect(cost.points.single.at, DateTime(2026, 12));
    expect(cost.points.single.unpriced, 3);
    expect(hours.points.single.parts, {'home': 100.5});
    final p = hours.points.single;
    expect(awakeParts(p.parts, p.asleep), {'sleep': 40.5, 'home': 60.0});
    // An older server says nothing of sleep.
    expect(awakeParts(p.parts, const {}), {'sleep': 0.0, 'home': 100.5});
  });

  test('a day without a location log has no hours; its path is the day',
      () async {
    final api = _StubApiClient(
      const ApiSuccess(
        body: '{"data":{"day":"2026-03-05","partial":false,'
            '"numbers":[{"key":"steps","unit":"steps","value":4180}],'
            '"hours":null,"places":[],"track":[]}}',
      ),
    );
    final d = await ApiMetricsRepository(api).day(DateTime(2026, 3, 5));
    expect(api.calls.single.$2, '/metrics/days/2026-03-05');
    expect((d.hours, d.numbers.single.value), (null, 4180.0));
  });

  test('muting is a PUT, unmuting a DELETE, the key escaped', () async {
    final api = _StubApiClient(const ApiSuccess(body: '{"data":{}}'));
    final repo = ApiMetricsRepository(api);
    await repo.setMuted('a/b', muted: true);
    await repo.setMuted('a', muted: false);
    expect(api.calls.map((c) => (c.$1, c.$2)), [
      ('PUT', '/metrics/mutes/a%2Fb'),
      ('DELETE', '/metrics/mutes/a'),
    ]);
  });

  test('an older personal-agent and a broken answer are said', () async {
    final api = _StubApiClient(
      const ApiPermanentFailure(statusCode: 404, message: 'x'),
    );
    final repo = ApiMetricsRepository(api);
    await expectLater(
      repo.report(30),
      throwsA(
        isA<MetricsException>().having(
          (e) => e.message,
          'message',
          contains('nie ma jeszcze wykresów'),
        ),
      ),
    );
    api.next = const ApiSuccess(body: '<html>');
    await expectLater(repo.report(30), throwsA(isA<MetricsException>()));
  });
}
