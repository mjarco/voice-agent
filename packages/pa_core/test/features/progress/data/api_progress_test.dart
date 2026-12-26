import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/features/progress/data/api_progress.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient() : super(baseUrl: 'https://test.com/api/v1');

  ApiResult nextResult = const ApiSuccess(body: '{"data":[]}');
  String? last;
  Map<String, dynamic>? lastData;

  @override
  Future<ApiResult> get(String path, {Map<String, dynamic>? queryParameters}) async {
    last = 'GET $path ${queryParameters ?? ''}'.trim();
    return nextResult;
  }

  @override
  Future<ApiResult> postJson(String path, {Map<String, dynamic>? data}) async {
    last = 'POST $path';
    lastData = data;
    return nextResult;
  }

  @override
  Future<ApiResult> delete(String path) async {
    last = 'DELETE $path';
    return nextResult;
  }
}

const _moved = {
  'at': '2026-12-25T18:00:00Z',
  'kind': 'said',
  'text': 'zadzwoniłem',
  'line': 'ruszone wczoraj: zadzwoniłem',
};

void main() {
  late _StubApiClient api;
  late ApiProgress progress;

  setUp(() {
    api = _StubApiClient();
    progress = ApiProgress(api);
  });

  ApiSuccess data(Object? v) => ApiSuccess(body: jsonEncode({'data': v}));

  test('a sentence on a commitment gives its entry', () async {
    api.nextResult = data({
      'entry': {'id': 'p1', 'kind': 'said', 'text': 'zadzwoniłem'},
      'triage': null,
    });
    final entry = await progress.sayOnCommitment('r1', 'zadzwoniłem');
    expect(api.last, 'POST /routines/r1/progress');
    expect(api.lastData, {'text': 'zadzwoniłem', 'source': 'phone'});
    expect(entry!.id, 'p1');
    expect(entry.isFile, isFalse);
  });

  test('on a triage\'s own commitment there is no entry', () async {
    api.nextResult = data({'entry': null, 'triage': {'id': 't1'}});
    expect(await progress.sayOnCommitment('r1', 'x'), isNull);
  });

  test('a sentence on a matter is its note', () async {
    api.nextResult = data({'id': 'e1', 'kind': 'note', 'text': 'x'});
    expect(await progress.sayOnMatter('m1', 'x'), 'e1');
    expect(api.last, 'POST /matters/m1/entries');
  });

  test('each sentence is taken back where it was said', () async {
    api.nextResult = const ApiSuccess();
    await progress.undoOnCommitment('r1', 'p1');
    expect(api.last, 'DELETE /routines/r1/progress/p1');
    await progress.undoOnMatter('m1', 'e1');
    expect(api.last, 'DELETE /matters/m1/entries/e1');
  });

  test('history tells a file from a sentence', () async {
    api.nextResult = data([
      {'id': 'p2', 'kind': 'file', 'text': 'umowa.pdf'},
      {'id': 'p1', 'kind': 'said', 'text': 'x'},
      {'text': 'no id'},
    ]);
    final got = await progress.history('r1');
    expect(got.map((e) => (e.id, e.isFile)), [('p2', true), ('p1', false)]);
  });

  test('moved keeps the rows it can open', () async {
    api.nextResult = data([
      {'kind': 'matter', 'id': 'm1', 'title': 'Remont', 'line': 'ruszone dziś'},
      {'kind': 'planet', 'id': 'x'},
      {'kind': 'conversation', 'id': ''},
    ]);
    final got = await progress.moved(days: 3);
    expect(api.last, 'GET /activity/moved {days: 3}');
    expect(got.single.subject, MovedSubject.matter);
    expect(got.single.title, 'Remont');
  });

  test('an older PA is told from a missing commitment', () async {
    api.nextResult = const ApiPermanentFailure(
      statusCode: 404,
      message: 'Not Found',
      body: '404 page not found',
    );
    await expectLater(
      progress.moved(),
      throwsA(isA<ProgressException>()
          .having((e) => e.unsupported, 'unsupported', true)),
    );
    api.nextResult = ApiPermanentFailure(
      statusCode: 404,
      message: 'Not Found',
      body: jsonEncode({
        'error': {'code': 'not_found', 'message': 'no such routine'},
      }),
    );
    await expectLater(
      progress.history('r1'),
      throwsA(isA<ProgressException>()
          .having((e) => e.unsupported, 'unsupported', false)
          .having((e) => e.message, 'message', 'no such routine')),
    );
  });

  group('the mark on what is listed', () {
    test('is read, and absent from an older PA', () {
      const line = 'ruszone wczoraj: zadzwoniłem';
      final item = TodayItem.fromMap(const {'kind': 'task', 'moved': _moved});
      expect(item.moved!.line, line);
      expect(TodayItem.fromMap(const {'kind': 'task'}).moved, isNull);
      expect(TodayMatter.fromMap(const {'moved': _moved}).moved!.line, line);
      expect(TodayMatter.fromMap(const {}).moved, isNull);
      expect(MatterSummary.fromMap(const {'id': 'm', 'moved': _moved}).moved!.line, line);
      expect(MatterSummary.fromMap(const {'id': 'm', 'moved': 7}).moved, isNull);
    });

    test('survives the agenda\'s and the routines\' round trip', () {
      final row = AgendaRoutineItem.fromMap(const {
        'routine_id': 'r1',
        'routine_name': 'Zadzwoń',
        'scheduled_for': '2026-12-24',
        'kind': 'one_off',
        'overdue': true,
        'moved': _moved,
      });
      final again = AgendaRoutineItem.fromMap(row.toMap());
      expect(again.overdue, isTrue);
      expect(again.moved!.line, _moved['line']);
      expect(again.moved!.at, DateTime.utc(2026, 12, 25, 18));
      final r = Routine.fromMap(const {'id': 'r1', 'name': 'x', 'moved': _moved});
      expect(Routine.fromMap(r.toMap()).moved!.kind, 'said');
    });

    test('a joined commitment\'s progress is a line of the matter\'s history', () {
      final e = MatterEntry.fromMap(const {'kind': 'progress', 'text': 'Zadzwoń: tak'});
      expect(e.kind, MatterEntryKind.progress);
      expect(e.removable, isFalse);
    });
  });
}
