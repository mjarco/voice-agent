import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:pa_core/core/models/transcript.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';

sealed class ApiResult {
  const ApiResult();
}

class ApiSuccess extends ApiResult {
  const ApiSuccess({this.body, this.statusCode});
  final String? body;

  /// Set by [ApiClient.request], for a caller that tells 200 from 201.
  final int? statusCode;
}

class ApiPermanentFailure extends ApiResult {
  const ApiPermanentFailure({
    required this.statusCode,
    required this.message,
    this.body,
  });
  final int statusCode;
  final String message;

  /// The response body, when the server sent one: an error envelope may carry
  /// a code and data the caller acts on (e.g. `409 overdue_occurrence`).
  final String? body;
}

class ApiTransientFailure extends ApiResult {
  const ApiTransientFailure({required this.reason, this.statusCode, this.body});
  final String reason;

  /// The HTTP status of a server error (408, 429, 5xx); null for a timeout or
  /// a connection error.
  final int? statusCode;

  /// The response body of a server error, when there was one: its error
  /// envelope may say why (e.g. `503 summary_unavailable`).
  final String? body;
}

class ApiNotConfigured extends ApiResult {
  const ApiNotConfigured();
}

/// The answer of [ApiClient.sendRaw]: any status, header names lower case.
/// [status] 0 means no answer came ([failure] says why).
class RawResponse {
  const RawResponse({
    required this.status,
    this.headers = const {},
    this.bytes = const [],
    this.failure,
  });

  final int status;
  final Map<String, String> headers;
  final List<int> bytes;
  final String? failure;

  String? header(String name) => headers[name.toLowerCase()];
}

class ApiClient {
  ApiClient({Dio? dio, this.baseUrl, this.token, this.appVersion})
      : _dio = dio ?? _createDefaultDio();

  final Dio _dio;
  final String? baseUrl;
  final String? token;

  /// Installed app version in wire form (e.g. `1.2.1+5`), reported to the
  /// backend via the `X-App-Version` header so the build on this device is
  /// queryable server-side. Null when not yet resolved — the header is simply
  /// omitted, and the backend treats its absence as unknown.
  final String? appVersion;

  Map<String, String> _headers({String? token}) => {
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        if (appVersion != null && appVersion!.isNotEmpty)
          'X-App-Version': appVersion!,
      };

  static Dio _createDefaultDio() {
    return Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(minutes: 2),
      followRedirects: false,
      maxRedirects: 0,
    ));
  }

  Future<ApiResult> post(
    Transcript transcript, {
    required String url,
    String? token,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        url,
        data: {
          'text': transcript.text,
          'timestamp':
              transcript.createdAt ~/ 1000, // ms to epoch seconds
          'language': transcript.language,
          'deviceId': transcript.deviceId,
          'subject': ?UtteranceSubject.ofKey(transcript.subject).toJson(),
        },
        options: Options(headers: _headers(token: token)),
      );

      final statusCode = response.statusCode ?? 0;
      if (statusCode >= 200 && statusCode < 300) {
        final dynamic data = response.data;
        final String? body =
            data == null ? null : (data is String ? data : jsonEncode(data));
        return ApiSuccess(body: body);
      }
      return classifyStatusCode(statusCode, response.statusMessage);
    } on DioException catch (e) {
      return classifyDioException(e);
    }
  }

  /// Test connection to the API endpoint without sending real data.
  /// Sends a minimal payload that does not pollute the user's backend.
  Future<ApiResult> testConnection({
    required String url,
    String? token,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        url,
        data: {'test': true},
        options: Options(headers: _headers(token: token)),
      );

      final statusCode = response.statusCode ?? 0;
      if (statusCode >= 200 && statusCode < 300) {
        return const ApiSuccess();
      }
      return classifyStatusCode(statusCode, response.statusMessage);
    } on DioException catch (e) {
      return classifyDioException(e);
    }
  }

  Future<ApiResult> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) {
    return request('GET', path, queryParameters: queryParameters);
  }

  Future<ApiResult> patch(
    String path, {
    Map<String, dynamic>? data,
  }) {
    return request('PATCH', path, data: data);
  }

  Future<ApiResult> postJson(
    String path, {
    Map<String, dynamic>? data,
  }) {
    return request('POST', path, data: data);
  }

  Future<ApiResult> delete(String path) {
    return request('DELETE', path);
  }

  Future<ApiResult> request(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (baseUrl == null) return const ApiNotConfigured();

    final url = '$baseUrl$path';
    try {
      final response = await _dio.request<dynamic>(
        url,
        data: data,
        queryParameters: queryParameters,
        options: Options(
          method: method,
          headers: _headers(token: token),
        ),
      );

      final statusCode = response.statusCode ?? 0;
      if (statusCode >= 200 && statusCode < 300) {
        final dynamic responseData = response.data;
        final String? body = responseData == null
            ? null
            : (responseData is String
                ? responseData
                : jsonEncode(responseData));
        return ApiSuccess(body: body, statusCode: statusCode);
      }
      return classifyStatusCode(statusCode, response.statusMessage,
          body: _bodyText(response.data));
    } on DioException catch (e) {
      return classifyDioException(e);
    }
  }

  /// A request whose body and answer are bytes, for the owner's file tree
  /// (ADR-API-144/145 of personal-agent): the answer's status and headers are
  /// the caller's to read (ETag, Content-Type, 304, 412, 428), so no status
  /// is an error here. A network failure answers status 0 with its reason.
  Future<RawResponse> sendRaw(
    String method,
    String path, {
    List<int>? body,
    Map<String, String> headers = const {},
    Map<String, dynamic>? queryParameters,
  }) async {
    if (baseUrl == null) {
      return const RawResponse(status: 0, failure: 'not configured');
    }
    final h = <String, String>{
      if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
      if (appVersion != null && appVersion!.isNotEmpty)
        'X-App-Version': appVersion!,
      if (body != null) 'Content-Type': 'application/octet-stream',
      ...headers,
    };
    try {
      final response = await _dio.request<List<int>>(
        '$baseUrl$path',
        data: body == null ? null : Stream.value(body),
        queryParameters: queryParameters,
        options: Options(
          method: method,
          headers: {
            ...h,
            if (body != null) Headers.contentLengthHeader: body.length,
          },
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          // A file may be large: no time limit on reading it.
          receiveTimeout: Duration.zero,
        ),
      );
      final out = <String, String>{};
      response.headers.forEach((k, v) => out[k.toLowerCase()] = v.join(', '));
      return RawResponse(
        status: response.statusCode ?? 0,
        headers: out,
        bytes: response.data ?? const [],
      );
    } on DioException catch (e) {
      return RawResponse(status: 0, failure: '${e.type.name}: ${e.message}');
    }
  }

  ApiResult classifyStatusCode(int statusCode, String? message,
      {String? body}) {
    if (statusCode == 408 || statusCode == 429 || statusCode >= 500) {
      return ApiTransientFailure(
        reason: 'Server error: $statusCode ${message ?? ''}',
        statusCode: statusCode,
        body: body,
      );
    }
    return ApiPermanentFailure(
      statusCode: statusCode,
      message: message ?? 'Request failed',
      body: body,
    );
  }

  ApiResult classifyDioException(DioException e) {
    final statusCode = e.response?.statusCode;
    if (statusCode != null) {
      return classifyStatusCode(statusCode, e.response?.statusMessage,
          body: _bodyText(e.response?.data));
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return ApiTransientFailure(reason: 'Timeout: ${e.type.name}');
      case DioExceptionType.connectionError:
        return ApiTransientFailure(reason: 'Connection error: ${e.message}');
      case DioExceptionType.cancel:
        return const ApiTransientFailure(reason: 'Request cancelled');
      default:
        return ApiTransientFailure(reason: 'Network error: ${e.message}');
    }
  }

  static String? _bodyText(dynamic data) {
    if (data == null) return null;
    if (data is String) return data;
    // A refused stream (an SSE route answering 4xx/5xx) carries its body as
    // a ResponseBody, which has no JSON form: no body then.
    if (data is ResponseBody) return null;
    try {
      return jsonEncode(data);
    } on JsonUnsupportedObjectError {
      return null;
    }
  }
}
