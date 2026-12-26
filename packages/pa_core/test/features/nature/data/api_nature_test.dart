import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/network/openings_port.dart';
import 'package:pa_core/features/nature/data/api_nature.dart';
import 'package:pa_core/features/openings/data/api_openings.dart';

class _Api extends ApiClient {
  _Api(this.result);

  ApiResult result;
  final calls = <(String, Object?)>[];

  @override
  Future<ApiResult> get(String path, {Map<String, dynamic>? queryParameters}) async {
    calls.add((path, null));
    return result;
  }

  @override
  Future<ApiResult> patch(String path, {Map<String, dynamic>? data}) async {
    calls.add((path, data));
    return result;
  }

  @override
  Future<ApiResult> postJson(String path, {Map<String, dynamic>? data}) async {
    calls.add((path, data));
    return result;
  }
}

void main() {
  test('only what the owner said is sent', () async {
    final api = _Api(
      const ApiSuccess(
        body: '{"data":{"kind":"idea","kind_label":"Pomysł","kind_by":"owner"}}',
      ),
    );
    final n = await ApiNature(api).say(NatureSubject.matter, 'm1', kind: 'idea');
    expect(n!.isIdea, isTrue);
    await ApiNature(api).say(
      NatureSubject.commitment,
      'r1',
      importance: '',
      details: {'occasion': 'w Castoramie'},
    );
    expect(api.calls[0].$1, '/matters/m1/nature');
    expect(api.calls[0].$2, {'kind': 'idea'});
    expect(api.calls[1].$1, '/routines/r1/nature');
    expect(api.calls[1].$2, {
      'importance': '',
      'details': {'occasion': 'w Castoramie'},
    });
  });

  test('a refusal carries PA\'s words; a missing route is an older PA', () async {
    final api = _Api(
      const ApiPermanentFailure(
        statusCode: 422,
        message: 'HTTP 422',
        body: '{"error":{"code":"validation","message":"nie ma takiego"}}',
      ),
    );
    await expectLater(
      ApiNature(api).words(),
      throwsA(
        isA<NatureException>()
            .having((e) => e.message, 'message', 'nie ma takiego')
            .having((e) => e.unsupported, 'unsupported', isFalse),
      ),
    );
    api.result = const ApiPermanentFailure(
      statusCode: 404,
      message: 'HTTP 404',
      body: '404 page not found',
    );
    await expectLater(
      ApiNature(api).words(),
      throwsA(
        isA<NatureException>().having((e) => e.unsupported, 'unsupported', true),
      ),
    );
  });

  test('openings: only a refusal for good lets them leave the device', () async {
    final api = _Api(const ApiSuccess(body: '{"data":{"refused":[]}}'));
    final port = ApiOpenings(api, client: 'desk');
    final o = Opening(
      id: 'a',
      kind: OpenedKind.file,
      ref: 'docs/x.md',
      openedAt: DateTime.utc(2026, 12, 26, 9),
    );
    expect(await port.send([o]), OpeningsSent.settled);
    expect(api.calls.single.$2, {
      'client': 'desk',
      'openings': [
        {
          'id': 'a',
          'kind': 'file',
          'ref': 'docs/x.md',
          'opened_at': '2026-12-26T09:00:00.000Z',
        },
      ],
    });
    ApiPermanentFailure refused(int code) =>
        ApiPermanentFailure(statusCode: code, message: 'x');
    for (final (ApiResult result, OpeningsSent want) in [
      (refused(404), OpeningsSent.settled),
      (refused(422), OpeningsSent.settled),
      (refused(401), OpeningsSent.later),
      (const ApiTransientFailure(reason: 'offline'), OpeningsSent.later),
      (const ApiNotConfigured(), OpeningsSent.later),
    ]) {
      api.result = result;
      expect(await port.send([o]), want, reason: '$result');
    }
    expect(await port.recent(), isEmpty);
  });
}
