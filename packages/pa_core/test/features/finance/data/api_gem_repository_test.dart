import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/finance/data/api_gem_repository.dart';
import 'package:pa_core/features/finance/domain/finance.dart';
import 'package:pa_core/features/finance/domain/gem.dart';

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
    calls.add((method, path, data));
    return next;
  }
}

// Made-up funds and returns.
const _settings =
    '{"id":3,"candidates":[{"symbol":"AAA","name":"Fund A","buy":"AA1"},'
    '{"symbol":"BBB","name":"Fund B","buy":""}],'
    '"defensive":{"symbol":"DDD","name":"Bonds","buy":"DD1"},'
    '"benchmark":{"symbol":"TTT","name":"Bills","buy":""},'
    '"absolute_on":"AAA","window_months":12,"accounts":["IKE","IKZE"],'
    '"created_at":"2026-01-01T00:00:00Z"}';

const _signal =
    '{"month":"2026-05","day":"2026-05-29","final":true,"settings_id":3,'
    '"returns":[{"symbol":"AAA","name":"Fund A","from":"2025-05-30","to":"2026-05-29","return_pct":7.5},'
    '{"symbol":"BBB","name":"Fund B","from":"2025-05-30","to":"2026-05-29","return_pct":3.25}],'
    '"defensive":{"symbol":"DDD","name":"Bonds","return_pct":1.1},'
    '"benchmark":{"symbol":"TTT","name":"Bills","return_pct":4},'
    '"tested":"AAA","absolute":true,"pick":"AAA","pick_name":"Fund A","buy":"AA1","changed":true}';

const _preview =
    '{"month":"2026-06","day":"2026-06-12","final":false,'
    '"returns":[{"symbol":"AAA","return_pct":2},{"symbol":"BBB","return_pct":1}],'
    '"defensive":{"symbol":"DDD","return_pct":1.5},"benchmark":{"symbol":"TTT","return_pct":4.1},'
    '"tested":"AAA","absolute":false,"pick":"DDD","pick_name":"Bonds","buy":"DD1","changed":true}';

const _body =
    '{"data":{"settings":$_settings,"default":false,"signal":$_signal,'
    '"preview":$_preview,"next_check":"2026-06-30",'
    '"accounts":[{"account":"IKE","value_pln":1000,"in_pick_pln":400,"cash_pln":50,"compliant":false,'
    '"steps":[{"action":"sell","code":"XX1","qty":3,"value_pln":550},'
    '{"action":"buy","code":"AA1","qty":5,"value_pln":600}]},'
    '{"account":"IKZE","value_pln":500,"in_pick_pln":495,"cash_pln":0,"compliant":true,"steps":[]}],'
    '"history":[$_signal],"backtest":[{"month":"2026-05","pick":"AAA","index":100}],'
    '"missing":["TTT"]}}';

void main() {
  test('the report: rule, signal, preview, accounts, history', () async {
    final api = _StubApiClient(const ApiSuccess(body: _body));
    final r = await ApiGemRepository(api).report();
    expect(api.calls.single.$1, 'GET');
    expect(api.calls.single.$2, '/finance/gem');
    expect(r.isDefault, isFalse);
    expect(r.settings.candidates.map((c) => c.symbol), ['AAA', 'BBB']);
    expect(r.settings.candidates.last.buy, '');
    expect(r.settings.absoluteOn, 'AAA');
    expect(r.settings.nameOf('DDD'), 'Bonds');
    expect(r.settings.nameOf('ZZZ'), 'ZZZ');
    final s = r.signal!;
    expect(s.isFinal, isTrue);
    expect(s.month, '2026-05');
    expect(s.returns.last.returnPct, 3.25);
    expect(s.testedReturn, 7.5);
    expect(s.benchmark.returnPct, 4);
    expect(s.defensivePick, isFalse);
    expect(s.changed, isTrue);
    final p = r.preview!;
    expect(p.isFinal, isFalse);
    expect(p.defensivePick, isTrue);
    expect(r.previewDiffers, isTrue);
    expect(r.nextCheck, '2026-06-30');
    expect(r.accounts.first.steps.map((x) => x.action), ['sell', 'buy']);
    expect(r.accounts.first.inPickPct, 40);
    expect(r.accounts.last.compliant, isTrue);
    expect(r.history.single.pick, 'AAA');
    expect(r.backtest.single.index, 100);
    expect(r.missing, ['TTT']);
  });

  test('before the first signal: no signal, no preview', () async {
    final api = _StubApiClient(
      const ApiSuccess(
        body:
            '{"data":{"settings":$_settings,"default":true,"signal":null,'
            '"preview":null,"next_check":"2026-06-30","accounts":[],'
            '"history":[],"backtest":[],"missing":[]}}',
      ),
    );
    final r = await ApiGemRepository(api).report();
    expect(r.isDefault, isTrue);
    expect(r.signal, isNull);
    expect(r.preview, isNull);
    expect(r.previewDiffers, isFalse);
  });

  test('a new rule is PUT whole', () async {
    final api = _StubApiClient(const ApiSuccess(body: '{"data":$_settings}'));
    final repo = ApiGemRepository(api);
    final settings = GemSettings.fromMap(
      jsonDecode(_settings) as Map<String, dynamic>,
    );
    final changed = settings.copyWith(
      candidates: [
        settings.candidates.first,
        settings.candidates.last.withBuy('BB1'),
      ],
      windowMonths: 6,
    );
    await repo.saveSettings(changed);
    final (method, path, data) = api.calls.single;
    expect(method, 'PUT');
    expect(path, '/finance/gem/settings');
    expect(data!['window_months'], 6);
    expect((data['candidates'] as List).last, {
      'symbol': 'BBB',
      'name': 'Fund B',
      'buy': 'BB1',
    });
    expect(data['absolute_on'], 'AAA');
    expect(data['accounts'], ['IKE', 'IKZE']);
    expect(data.containsKey('id'), isFalse);
  });

  test('a refused rule says why', () async {
    final api = _StubApiClient(
      const ApiPermanentFailure(
        statusCode: 400,
        message: 'Bad Request',
        body:
            '{"error":{"code":"invalid_request","message":"window_months: 1–24"}}',
      ),
    );
    expect(
      () => ApiGemRepository(api).saveSettings(const GemSettings()),
      throwsA(
        isA<FinanceException>().having(
          (e) => e.message,
          'message',
          'window_months: 1–24',
        ),
      ),
    );
  });

  test('an older personal-agent', () async {
    final api = _StubApiClient(
      const ApiPermanentFailure(statusCode: 404, message: 'Not Found'),
    );
    expect(
      () => ApiGemRepository(api).report(),
      throwsA(isA<FinanceException>()),
    );
  });
}
