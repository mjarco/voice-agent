import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/transcript.dart';
import 'package:pa_core/core/network/api_client.dart';

void main() {
  late Dio dio;
  late ApiClient client;

  final transcript = Transcript(
    id: 'tx-1',
    text: 'Hello world',
    language: 'en',
    audioDurationMs: 5000,
    deviceId: 'dev-1',
    createdAt: 1710000000000,
  );

  setUp(() {
    dio = Dio();
    dio.httpClientAdapter = _MockAdapter();
    client = ApiClient(dio: dio);
  });

  group('ApiClient', () {
    test('a transcript said on a matter carries its subject (ADR-NET-008)', () async {
      await client.post(
        Transcript(
          id: 'tx-2', text: 'Kasia przysłała wycenę', deviceId: 'dev-1',
          createdAt: 1710000000000, subject: 'matter:m-1',
        ),
        url: 'https://example.com/api',
      );
      final body = _MockAdapter.lastRequestData as Map<String, dynamic>;
      expect(body['subject'], {'kind': 'matter', 'matter_id': 'm-1'});

      await client.post(transcript, url: 'https://example.com/api');
      expect((_MockAdapter.lastRequestData as Map<String, dynamic>).containsKey('subject'), isFalse);
    });

    test('200 response returns ApiSuccess', () async {
      _MockAdapter.nextStatusCode = 200;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
        token: 'test-token',
      );
      expect(result, isA<ApiSuccess>());
    });

    test('201 response returns ApiSuccess', () async {
      _MockAdapter.nextStatusCode = 201;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiSuccess>());
    });

    test('400 response returns ApiPermanentFailure', () async {
      _MockAdapter.nextStatusCode = 400;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiPermanentFailure>());
      expect((result as ApiPermanentFailure).statusCode, 400);
    });

    test('401 response returns ApiPermanentFailure', () async {
      _MockAdapter.nextStatusCode = 401;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiPermanentFailure>());
    });

    test('422 response returns ApiPermanentFailure', () async {
      _MockAdapter.nextStatusCode = 422;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiPermanentFailure>());
    });

    test('500 response returns ApiTransientFailure', () async {
      _MockAdapter.nextStatusCode = 500;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiTransientFailure>());
    });

    test('503 response returns ApiTransientFailure', () async {
      _MockAdapter.nextStatusCode = 503;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiTransientFailure>());
    });

    test('429 response returns ApiTransientFailure', () async {
      _MockAdapter.nextStatusCode = 429;
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiTransientFailure>());
    });

    test('connection error returns ApiTransientFailure', () async {
      _MockAdapter.shouldThrow = DioException(
        requestOptions: RequestOptions(path: '/'),
        type: DioExceptionType.connectionError,
        message: 'No internet',
      );
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiTransientFailure>());
      expect(
        (result as ApiTransientFailure).reason,
        contains('Connection error'),
      );
    });

    test('timeout returns ApiTransientFailure', () async {
      _MockAdapter.shouldThrow = DioException(
        requestOptions: RequestOptions(path: '/'),
        type: DioExceptionType.connectionTimeout,
      );
      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );
      expect(result, isA<ApiTransientFailure>());
      expect(
        (result as ApiTransientFailure).reason,
        contains('Timeout'),
      );
    });

    test('sends correct JSON body shape', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastRequestData = null;

      await client.post(
        transcript,
        url: 'https://example.com/api',
        token: 'my-token',
      );

      final data = _MockAdapter.lastRequestData as Map<String, dynamic>;
      expect(data['text'], 'Hello world');
      expect(data['timestamp'], isA<int>());
      expect(data['language'], 'en');
      expect(data['deviceId'], 'dev-1');
    });

    test('sends Authorization header when token provided', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastHeaders = null;

      await client.post(
        transcript,
        url: 'https://example.com/api',
        token: 'my-token',
      );

      expect(
        _MockAdapter.lastHeaders?['Authorization'],
        'Bearer my-token',
      );
    });

    test('omits Authorization header when token is null', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastHeaders = null;

      await client.post(
        transcript,
        url: 'https://example.com/api',
      );

      expect(_MockAdapter.lastHeaders?['Authorization'], isNull);
    });

    test('sends X-App-Version header when appVersion provided', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastHeaders = null;
      final versioned = ApiClient(dio: dio, appVersion: '1.2.1+5');

      await versioned.post(
        transcript,
        url: 'https://example.com/api',
      );

      expect(_MockAdapter.lastHeaders?['X-App-Version'], '1.2.1+5');
    });

    test('omits X-App-Version header when appVersion is null', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastHeaders = null;

      await client.post(
        transcript,
        url: 'https://example.com/api',
      );

      expect(_MockAdapter.lastHeaders?['X-App-Version'], isNull);
    });

    test('testConnection also carries X-App-Version', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastHeaders = null;
      final versioned = ApiClient(dio: dio, appVersion: '1.2.1+5');

      await versioned.testConnection(url: 'https://example.com/api');

      expect(_MockAdapter.lastHeaders?['X-App-Version'], '1.2.1+5');
    });

    test('body in ApiSuccess is valid JSON when server returns JSON object',
        () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.nextResponseBody = '{"message": "Done", "status": "ok"}';

      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );

      expect(result, isA<ApiSuccess>());
      final body = (result as ApiSuccess).body;
      expect(body, isNotNull);
      // Must be parseable JSON — this would throw if body is Dart's Map.toString()
      final parsed = jsonDecode(body!) as Map<String, dynamic>;
      expect(parsed['message'], 'Done');
      expect(parsed['status'], 'ok');
    });

    test('body in ApiSuccess preserves message field for TTS', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.nextResponseBody =
          '{"message": "Zrozumiałem", "language": "pl"}';

      final result = await client.post(
        transcript,
        url: 'https://example.com/api',
      );

      final body = (result as ApiSuccess).body!;
      final parsed = jsonDecode(body) as Map<String, dynamic>;
      expect(parsed['message'], 'Zrozumiałem');
      expect(parsed['language'], 'pl');
    });
  });

  group('Generic methods', () {
    late ApiClient configuredClient;

    setUp(() {
      dio = Dio();
      dio.httpClientAdapter = _MockAdapter();
      configuredClient = ApiClient(
        dio: dio,
        baseUrl: 'https://agent.jarco.casa/api/v1',
        token: 'test-token',
      );
    });

    test('get sends GET with correct URL', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastRequestMethod = null;

      final result = await configuredClient.get('/agenda',
          queryParameters: {'date': '2026-04-18'});

      expect(result, isA<ApiSuccess>());
      expect(_MockAdapter.lastRequestPath,
          'https://agent.jarco.casa/api/v1/agenda');
      expect(_MockAdapter.lastRequestMethod, 'GET');
    });

    test('request sends POST with data', () async {
      _MockAdapter.nextStatusCode = 200;

      final result = await configuredClient.request(
        'POST',
        '/records/abc/done',
        data: {'note': 'completed'},
      );

      expect(result, isA<ApiSuccess>());
      expect(_MockAdapter.lastRequestPath,
          'https://agent.jarco.casa/api/v1/records/abc/done');
      expect(_MockAdapter.lastRequestMethod, 'POST');
      expect(
        (_MockAdapter.lastRequestData as Map<String, dynamic>)['note'],
        'completed',
      );
    });

    test('patch sends PATCH with data', () async {
      _MockAdapter.nextStatusCode = 200;

      final result = await configuredClient.patch(
        '/routines/abc/occurrences/xyz',
        data: {'status': 'done'},
      );

      expect(result, isA<ApiSuccess>());
      expect(_MockAdapter.lastRequestMethod, 'PATCH');
    });

    test('postJson sends POST with data', () async {
      _MockAdapter.nextStatusCode = 200;

      final result = await configuredClient.postJson(
        '/records/abc/done',
        data: {'note': 'completed'},
      );

      expect(result, isA<ApiSuccess>());
      expect(_MockAdapter.lastRequestPath,
          'https://agent.jarco.casa/api/v1/records/abc/done');
      expect(_MockAdapter.lastRequestMethod, 'POST');
      expect(
        (_MockAdapter.lastRequestData as Map<String, dynamic>)['note'],
        'completed',
      );
    });

    test('postJson sends POST without data', () async {
      _MockAdapter.nextStatusCode = 200;

      final result = await configuredClient.postJson('/records/abc/done');

      expect(result, isA<ApiSuccess>());
      expect(_MockAdapter.lastRequestMethod, 'POST');
    });

    test('postJson returns ApiNotConfigured when baseUrl is null', () async {
      final unconfigured = ApiClient(dio: dio);
      final result = await unconfigured.postJson('/records/abc/done');

      expect(result, isA<ApiNotConfigured>());
    });

    test('postJson classifies 500 as ApiTransientFailure', () async {
      _MockAdapter.nextStatusCode = 500;

      final result = await configuredClient.postJson('/records/abc/done');

      expect(result, isA<ApiTransientFailure>());
    });

    test('postJson classifies 400 as ApiPermanentFailure', () async {
      _MockAdapter.nextStatusCode = 400;

      final result = await configuredClient.postJson('/records/abc/done');

      expect(result, isA<ApiPermanentFailure>());
    });

    test('ApiPermanentFailure keeps the error body', () async {
      final body = {
        'data': {'routine_id': 'r1', 'scheduled_for': '2026-10-01'},
        'error': {'code': 'overdue_occurrence', 'message': 'owed'},
      };
      _MockAdapter.shouldThrow = DioException(
        requestOptions: RequestOptions(path: '/routines/r1/edit'),
        response: Response(
          requestOptions: RequestOptions(path: '/routines/r1/edit'),
          statusCode: 409,
          data: body,
        ),
        type: DioExceptionType.badResponse,
      );

      final result = await configuredClient.postJson('/routines/r1/edit');

      expect(result, isA<ApiPermanentFailure>());
      final failure = result as ApiPermanentFailure;
      expect(failure.statusCode, 409);
      expect(jsonDecode(failure.body!), body);
    });

    test('ApiTransientFailure keeps the status and the error body', () async {
      final body = {
        'data': null,
        'error': {'code': 'summary_unavailable', 'message': 'off'},
      };
      _MockAdapter.shouldThrow = DioException(
        requestOptions: RequestOptions(path: '/conversations/c1/summary'),
        response: Response(
          requestOptions: RequestOptions(path: '/conversations/c1/summary'),
          statusCode: 503,
          data: body,
        ),
        type: DioExceptionType.badResponse,
      );

      final result = await configuredClient.get('/conversations/c1/summary');

      expect(result, isA<ApiTransientFailure>());
      final failure = result as ApiTransientFailure;
      expect(failure.statusCode, 503);
      expect(jsonDecode(failure.body!), body);
      expect(failure.reason, startsWith('Server error: 503'));
    });

    test('delete sends DELETE', () async {
      _MockAdapter.nextStatusCode = 200;

      final result =
          await configuredClient.delete('/conversations/abc/events/xyz');

      expect(result, isA<ApiSuccess>());
      expect(_MockAdapter.lastRequestMethod, 'DELETE');
    });

    test('injects Authorization header', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastHeaders = null;

      await configuredClient.get('/plan');

      expect(
        _MockAdapter.lastHeaders?['Authorization'],
        'Bearer test-token',
      );
    });

    test('omits Authorization header when token is null', () async {
      final noTokenClient = ApiClient(
        dio: dio,
        baseUrl: 'https://example.com/api/v1',
      );
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.lastHeaders = null;

      await noTokenClient.get('/plan');

      expect(_MockAdapter.lastHeaders?['Authorization'], isNull);
    });

    test('returns ApiNotConfigured when baseUrl is null', () async {
      final unconfigured = ApiClient(dio: dio);
      final result = await unconfigured.get('/agenda');

      expect(result, isA<ApiNotConfigured>());
    });

    test('classifies 500 as ApiTransientFailure', () async {
      _MockAdapter.nextStatusCode = 500;

      final result = await configuredClient.get('/plan');

      expect(result, isA<ApiTransientFailure>());
    });

    test('classifies 400 as ApiPermanentFailure', () async {
      _MockAdapter.nextStatusCode = 400;

      final result = await configuredClient.get('/plan');

      expect(result, isA<ApiPermanentFailure>());
    });

    test('no double slash in composed URL path', () async {
      _MockAdapter.nextStatusCode = 200;

      await configuredClient.get('/agenda');

      final path = _MockAdapter.lastRequestPath!;
      final afterScheme = path.replaceFirst(RegExp(r'https?://'), '');
      expect(afterScheme, isNot(contains('//')));
    });

    test('200 response body is valid JSON', () async {
      _MockAdapter.nextStatusCode = 200;
      _MockAdapter.nextResponseBody = '{"data": {"items": []}}';

      final result = await configuredClient.get('/agenda');

      expect(result, isA<ApiSuccess>());
      final body = (result as ApiSuccess).body;
      expect(body, isNotNull);
      final parsed = jsonDecode(body!) as Map<String, dynamic>;
      expect(parsed['data'], isA<Map>());
    });
  });
}

class _MockAdapter implements HttpClientAdapter {
  static int nextStatusCode = 200;
  static String nextResponseBody = '{"ok":true}';
  static DioException? shouldThrow;
  static dynamic lastRequestData;
  static Map<String, dynamic>? lastHeaders;
  static String? lastRequestMethod;
  static String? lastRequestPath;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequestData = options.data;
    lastHeaders = options.headers;
    lastRequestMethod = options.method;
    lastRequestPath = options.path;

    if (shouldThrow != null) {
      final e = shouldThrow!;
      shouldThrow = null;
      throw e;
    }

    final code = nextStatusCode;
    nextStatusCode = 200; // reset

    if (code >= 400) {
      throw DioException(
        requestOptions: options,
        response: Response(
          requestOptions: options,
          statusCode: code,
          statusMessage: 'Error $code',
        ),
        type: DioExceptionType.badResponse,
      );
    }

    final body = nextResponseBody;
    nextResponseBody = '{"ok":true}'; // reset

    return ResponseBody.fromString(
      body,
      code,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
