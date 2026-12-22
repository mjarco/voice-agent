import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/diet/data/api_diet_repository.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient() : super(baseUrl: 'https://test.com/api/v1');

  ApiResult nextResult = const ApiSuccess(
    body: '{"data":{"id":"m1","day":"2026-12-22","time":"12:00",'
        '"name":"Pączek","estimate":{"kcal":300}}}',
  );
  final calls = <(String, String, Map<String, dynamic>?)>[];

  @override
  Future<ApiResult> request(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add((method, path, data));
    return nextResult;
  }
}

void main() {
  late _StubApiClient client;
  late ApiDietRepository repo;

  setUp(() {
    client = _StubApiClient();
    repo = ApiDietRepository(client);
  });

  // personal-agent knows web / phone / chat / migration; a desk write is
  // sent as the phone's (desk-agent A13 D2).
  test('a free meal is logged by name and kcal as source phone', () async {
    final meal = await repo.logMeal(name: 'Pączek', kcal: 300, time: '09:15');
    expect(meal.id, 'm1');
    final (method, path, body) = client.calls.single;
    expect((method, path), ('POST', '/diet/meals'));
    expect(body, {
      'name': 'Pączek',
      'estimate': {'kcal': 300},
      'time': '09:15',
      'source': 'phone',
    });
  });

  test('a free meal without an hour sends none', () async {
    await repo.logMeal(name: 'Pączek', kcal: 300);
    expect(client.calls.single.$3!.containsKey('time'), isFalse);
  });

  test('a planned meal and an own meal eaten are sent as source phone',
      () async {
    await repo.eatPlanned('p1');
    await repo.eatOwnMeal('om1');
    expect(client.calls[0].$3, {'menu_entry_id': 'p1', 'source': 'phone'});
    expect(client.calls[1].$3, {'own_meal': 'om1', 'source': 'phone'});
  });

  test('a target is sent as source phone, with its day', () async {
    client.nextResult = const ApiSuccess(body: '{"data":{}}');
    await repo.setTarget(
        kcalMin: 1800, kcalMax: 2200, reserveKcal: 300, from: '2026-12-23');
    expect(client.calls.single.$3, {
      'kcal_min': 1800,
      'kcal_max': 2200,
      'reserve_kcal': 300,
      'from': '2026-12-23',
      'source': 'phone',
    });
  });
}
