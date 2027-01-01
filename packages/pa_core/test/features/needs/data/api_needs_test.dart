import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/features/needs/data/api_needs.dart';

const _board =
    '{"data":{"subject":{"kind":"meal","id":"e1","name":"Pierogi",'
    '"day":"2027-01-03"},"buying":true,"switched":false,"missing":1,'
    '"waiting":1,"ready":false,"needs":['
    '{"id":"","text":"mąka","state":"proposed","by":"recipe","front":false},'
    '{"id":"n1","text":"twaróg","state":"approved","by":"owner",'
    '"front":false,"place":"list","item_id":"i1"}]}}';

/// Answers every request with [result] and records it.
class _Client extends ApiClient {
  _Client(this.result) : super(baseUrl: 'http://pa.test/api/v1');

  ApiResult result;
  final calls = <String>[];
  Map<String, dynamic>? sent;

  @override
  Future<ApiResult> request(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add('$method $path');
    sent = data;
    return result;
  }
}

void main() {
  test('reads a board', () async {
    final client = _Client(const ApiSuccess(body: _board));
    final b = await ApiNeeds(client).of(NeedSubjectKind.meal, 'e1');
    expect(client.calls, ['GET /needs/meal/e1']);
    expect(b.subject.day, '2027-01-03');
    expect((b.buying, b.switched, b.missing, b.waiting), (true, false, 1, 1));
    expect(b.needs.first.isStored, isFalse);
    expect(b.needs.last.place, NeedPlace.list);
  });

  test('every write has its route and sends only what changes', () async {
    final client = _Client(const ApiSuccess(body: _board));
    final api = ApiNeeds(client);
    await api.add(NeedSubjectKind.meal, 'e1', 'mąka', state: NeedState.have);
    expect(client.sent, {'text': 'mąka', 'state': 'have'});
    await api.edit('n1', front: true);
    expect(client.sent, {'front': true});
    await api.remove('n1');
    await api.setBuying(NeedSubjectKind.matter, 'm1', on: true);
    await api.setBuying(NeedSubjectKind.matter, 'm1', on: false);
    expect(client.calls, [
      'POST /needs/meal/e1',
      'PATCH /needs/n1',
      'DELETE /needs/n1',
      'PUT /needs/matter/m1/buying',
      'DELETE /needs/matter/m1/buying',
    ]);
  });

  Matcher throwsNeeds({required bool unsupported}) => throwsA(
    isA<NeedsException>().having(
      (e) => e.unsupported,
      'unsupported',
      unsupported,
    ),
  );

  test('an older personal-agent is not an error of this one', () async {
    final client = _Client(
      const ApiPermanentFailure(
        statusCode: 404,
        message: 'Not Found',
        body: '404 page not found',
      ),
    );
    final api = ApiNeeds(client);
    await expectLater(api.background(), throwsNeeds(unsupported: true));
    client.result = const ApiPermanentFailure(
      statusCode: 404,
      message: 'Not Found',
      body: '{"error":{"code":"not_found","message":"need not found"}}',
    );
    await expectLater(
      api.remove('n1'),
      throwsNeeds(unsupported: false),
    );
  });

  test('an answer it cannot read is refused', () async {
    final client = _Client(const ApiSuccess(body: '{"data":{"needs":[]}}'));
    await expectLater(
      ApiNeeds(client).of(NeedSubjectKind.meal, 'e1'),
      throwsNeeds(unsupported: false),
    );
  });
}
