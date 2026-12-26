import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:pa_core/features/triage/data/api_triages.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient() : super(baseUrl: 'https://test.com/api/v1');

  ApiResult nextResult = const ApiSuccess(body: '{"data":[]}');
  String? lastPath;
  Map<String, dynamic>? lastParams;
  Map<String, dynamic>? lastData;

  @override
  Future<ApiResult> get(String path, {Map<String, dynamic>? queryParameters}) async {
    lastPath = path;
    lastParams = queryParameters;
    return nextResult;
  }

  @override
  Future<ApiResult> postJson(String path, {Map<String, dynamic>? data}) async {
    lastPath = path;
    lastData = data;
    return nextResult;
  }
}

const _triage = {
  'id': 't1',
  'subject_kind': 'matter',
  'subject_id': 'm1',
  'title': 'Wymienić kran',
  'matter_id': 'm1',
  'routine_id': 'r1',
  'day': '2026-12-22',
  'slot': '12:30',
  'picked': 'quiet_matter',
  'stuck_since': '2026-11-27',
  'open': true,
};

void main() {
  late _StubApiClient api;
  late ApiTriages triages;

  setUp(() {
    api = _StubApiClient();
    triages = ApiTriages(api);
  });

  test('open reads the open triages', () async {
    api.nextResult = ApiSuccess(body: jsonEncode({'data': [_triage]}));
    final got = await triages.open();
    expect(api.lastPath, '/triages');
    expect(api.lastParams, {'state': 'open'});
    expect(got.single.routineId, 'r1');
    expect(got.single.why(DateTime(2026, 12, 21)), 'nic się nie dzieje od 24 dni');
    expect(got.single.why(DateTime(2026, 11, 28)), 'nic się nie dzieje od 1 dnia');
  });

  test('postpone sends the reason, the words, the day and the phone as source', () async {
    api.nextResult = ApiSuccess(body: jsonEncode({'data': _triage}));
    await triages.postpone('t1',
        reason: TriageReason.waitingForSomeone, text: ' brat ', until: DateTime(2026, 12, 28));
    expect(api.lastPath, '/triages/t1/postpone');
    expect(api.lastData, {
      'reason': 'waiting_for_someone',
      'text': 'brat',
      'until': '2026-12-28',
      'source': 'phone',
    });
  });

  test('moved sends what was done; an older PA has no such answer', () async {
    api.nextResult = ApiSuccess(body: jsonEncode({'data': _triage}));
    await triages.moved('t1', 'wysłałem');
    expect(api.lastPath, '/triages/t1/moved');
    expect(api.lastData, {'text': 'wysłałem', 'source': 'phone'});
    api.nextResult = const ApiPermanentFailure(
        statusCode: 404, message: 'Not Found', body: '404 page not found');
    await expectLater(
      triages.moved('t1', 'x'),
      throwsA(isA<TriageException>()
          .having((e) => e.unsupported, 'unsupported', true)),
    );
  });

  test('a closed triage is a refusal with PA\'s message', () async {
    api.nextResult = ApiPermanentFailure(
      statusCode: 409,
      message: 'Conflict',
      body: jsonEncode({
        'error': {'code': 'triage_closed', 'message': 'triage is closed'},
      }),
    );
    await expectLater(
      triages.talk('t1'),
      throwsA(isA<TriageException>()
          .having((e) => e.closed, 'closed', true)
          .having((e) => e.message, 'message', 'triage is closed')),
    );
  });

  test('offline is a TriageException', () async {
    api.nextResult = const ApiTransientFailure(reason: 'offline');
    await expectLater(triages.open(), throwsA(isA<TriageException>()));
  });

  test('days stuck count calendar days over the spring clock change', () {
    final t = Triage.fromMap(const {
      'id': 't', 'subject_kind': 'task', 'subject_id': 'r', 'title': 'x',
      'routine_id': 'r', 'day': '2026-04-01', 'slot': '12:30',
      'picked': 'late_task', 'stuck_since': '2026-03-20', 'open': true,
    });
    expect(t.daysStuck(DateTime(2026, 4, 1)), 12);
  });
}
