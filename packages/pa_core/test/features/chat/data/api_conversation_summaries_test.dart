import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/chat/data/api_conversation_summaries.dart';
import 'package:pa_core/features/chat/domain/conversation_summaries.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient() : super(baseUrl: 'https://test.com/api/v1');

  ApiResult next = const ApiSuccess(body: '{"data":null}');
  String? lastPath;
  Map<String, dynamic>? lastQuery;

  @override
  Future<ApiResult> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    lastPath = path;
    lastQuery = queryParameters;
    return next;
  }
}

String _error(String code, String message) => jsonEncode({
  'data': null,
  'error': {'code': code, 'message': message},
});

void main() {
  late _StubApiClient api;
  late ApiConversationSummaries summaries;

  setUp(() {
    api = _StubApiClient();
    summaries = ApiConversationSummaries(api);
  });

  test('asks for a whole conversation with no bounds and reads the answer', () async {
    api.next = ApiSuccess(
      body: jsonEncode({
        'data': {
          'conversation_id': 'c1',
          'text': 'Pytanie o naprawę UPS-a.',
          'model': 'sonnet',
          'made_at': '2026-12-23T10:00:00Z',
          'seconds': 2.7,
          'turns': 10,
          'kept': false,
          'current': true,
        },
      }),
    );

    final s = await summaries.summary('c1');

    expect(api.lastPath, '/conversations/c1/summary');
    expect(api.lastQuery, isNull);
    expect(s.conversationId, 'c1');
    expect(s.text, 'Pytanie o naprawę UPS-a.');
    expect(s.model, 'sonnet');
    expect(s.madeAt, DateTime.utc(2026, 12, 23, 10));
    expect(s.seconds, 2.7);
    expect(s.turns, 10);
    expect(s.kept, isFalse);
    expect(s.current, isTrue);
  });

  test('a joined part is asked by its bounds; write=0 only when asked', () async {
    api.next = ApiSuccess(
      body: jsonEncode({
        'data': {
          'conversation_id': 'c1',
          'from_event_id': 'e1',
          'to_event_id': 'e9',
          'text': 'Część.',
          'kept': true,
          'current': false,
        },
      }),
    );

    final s = await summaries.summary(
      'c1',
      fromEventId: 'e1',
      toEventId: 'e9',
      write: false,
    );

    expect(api.lastQuery, {
      'from_event_id': 'e1',
      'to_event_id': 'e9',
      'write': '0',
    });
    expect(s.fromEventId, 'e1');
    expect(s.toEventId, 'e9');
    expect(s.kept, isTrue);
    expect(s.current, isFalse);

    await summaries.summary('c1', fromEventId: '', toEventId: 'e9');
    expect(api.lastQuery, {'to_event_id': 'e9'});
  });

  group('failures', () {
    Future<ConversationSummaryException> failing(ApiResult result) async {
      api.next = result;
      try {
        await summaries.summary('c1');
      } on ConversationSummaryException catch (e) {
        return e;
      }
      fail('no exception');
    }

    test('404 not_found and no_summary, with the server message', () async {
      final notFound = await failing(
        ApiPermanentFailure(
          statusCode: 404,
          message: 'Not Found',
          body: _error('not_found', 'Nie ma takiej rozmowy albo jej fragmentu'),
        ),
      );
      expect(notFound.failure, SummaryFailure.notFound);
      expect(notFound.message, 'Nie ma takiej rozmowy albo jej fragmentu');

      final none = await failing(
        ApiPermanentFailure(
          statusCode: 404,
          message: 'Not Found',
          body: _error('no_summary', 'Ta rozmowa nie ma jeszcze podsumowania'),
        ),
      );
      expect(none.failure, SummaryFailure.noSummary);
    });

    test('a 404 with no envelope is a server without the route', () async {
      final e = await failing(
        const ApiPermanentFailure(
          statusCode: 404,
          message: 'Not Found',
          body: '404 page not found',
        ),
      );
      expect(e.failure, SummaryFailure.unsupported);
    });

    test('503 summary_unavailable and 502 summary_failed', () async {
      final off = await failing(
        ApiTransientFailure(
          reason: 'Server error: 503',
          statusCode: 503,
          body: _error('summary_unavailable', 'Podsumowania są wyłączone'),
        ),
      );
      expect(off.failure, SummaryFailure.unavailable);
      expect(off.message, 'Podsumowania są wyłączone');

      final failed = await failing(
        ApiTransientFailure(
          reason: 'Server error: 502',
          statusCode: 502,
          body: _error('summary_failed', 'Model nie odpowiedział'),
        ),
      );
      expect(failed.failure, SummaryFailure.failed);
    });

    test('anything else is other', () async {
      final timeout = await failing(
        const ApiTransientFailure(reason: 'Timeout: receiveTimeout'),
      );
      expect(timeout.failure, SummaryFailure.other);
      expect(timeout.message, 'Timeout: receiveTimeout');

      expect(
        (await failing(const ApiNotConfigured())).failure,
        SummaryFailure.other,
      );
      expect(
        (await failing(const ApiSuccess(body: '{"data":{"text":""}}'))).failure,
        SummaryFailure.other,
      );
      expect(
        (await failing(const ApiSuccess(body: 'not json'))).failure,
        SummaryFailure.other,
      );
    });
  });
}
