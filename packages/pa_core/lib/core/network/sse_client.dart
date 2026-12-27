import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:pa_core/core/network/api_client.dart';

class SseEvent {
  const SseEvent({this.event, required this.data, this.id});
  final String? event;
  final String data;
  final String? id;
}

class SseClient {
  SseClient({required this.apiClient, Dio? dio})
      : _dio = dio ?? _createSseDio();

  final ApiClient apiClient;
  final Dio _dio;

  static Dio _createSseDio() {
    return Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(minutes: 10),
      followRedirects: false,
      maxRedirects: 0,
      responseType: ResponseType.stream,
    ));
  }

  Stream<SseEvent> post(
    String path, {
    required Map<String, dynamic> data,
  }) {
    final controller = StreamController<SseEvent>();

    if (apiClient.baseUrl == null) {
      controller.addError(const ApiNotConfigured());
      controller.close();
      return controller.stream;
    }

    final url = '${apiClient.baseUrl}$path';
    _startStream(controller, url, data);

    return controller.stream;
  }

  /// A stream read with GET (ADR-API-161's `/api/v1/changes`): the same
  /// events as [post], with no body.
  /// How long [get] waits for the next bytes before it gives up. PA's
  /// change stream pings every 25 s, so a connection dropped without a word
  /// (the Mac asleep, another Wi-Fi) is noticed within this, not after the
  /// ten minutes a chat answer may take.
  static const getIdleTimeout = Duration(seconds: 75);

  Stream<SseEvent> get(String path) {
    final controller = StreamController<SseEvent>();
    if (apiClient.baseUrl == null) {
      controller.addError(const ApiNotConfigured());
      controller.close();
      return controller.stream;
    }
    final url = '${apiClient.baseUrl}$path';
    // A listener that stops cancels the request, so the open stream does not
    // outlive it.
    final cancel = CancelToken();
    controller.onCancel = () => cancel.cancel();
    _consume(
      controller,
      () => _dio.get<ResponseBody>(
        url,
        cancelToken: cancel,
        options: Options(
          headers: _headers(json: false),
          responseType: ResponseType.stream,
          receiveTimeout: getIdleTimeout,
        ),
      ),
    );
    return controller.stream;
  }

  Map<String, String> _headers({required bool json}) => {
        if (json) 'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        if (apiClient.token != null && apiClient.token!.isNotEmpty)
          'Authorization': 'Bearer ${apiClient.token}',
      };

  Future<void> _startStream(
    StreamController<SseEvent> controller,
    String url,
    Map<String, dynamic> data,
  ) =>
      _consume(
        controller,
        () => _dio.post<ResponseBody>(
          url,
          data: data,
          options: Options(
            headers: _headers(json: true),
            responseType: ResponseType.stream,
          ),
        ),
      );

  Future<void> _consume(
    StreamController<SseEvent> controller,
    Future<Response<ResponseBody>> Function() request,
  ) async {
    try {
      final response = await request();

      final stream = response.data!.stream;
      String buffer = '';
      String? currentEvent;
      String? currentId;
      final dataLines = <String>[];

      // One decoder for the whole stream: a character split across two
      // chunks is not broken.
      await for (final text
          in stream.cast<List<int>>().transform(utf8.decoder)) {
        buffer += text;
        while (buffer.contains('\n')) {
          final newlineIndex = buffer.indexOf('\n');
          var line = buffer.substring(0, newlineIndex);
          buffer = buffer.substring(newlineIndex + 1);

          if (line.endsWith('\r')) {
            line = line.substring(0, line.length - 1);
          }

          if (line.isEmpty) {
            if (dataLines.isNotEmpty) {
              controller.add(SseEvent(
                event: currentEvent,
                data: dataLines.join('\n'),
                id: currentId,
              ));
            }
            currentEvent = null;
            currentId = null;
            dataLines.clear();
          } else if (line.startsWith('data:')) {
            dataLines.add(line.substring(5).trimLeft());
          } else if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trimLeft();
          } else if (line.startsWith('id:')) {
            currentId = line.substring(3).trimLeft();
          }
          // Lines starting with ':' are comments — ignored
        }
      }

      if (dataLines.isNotEmpty) {
        controller.add(SseEvent(
          event: currentEvent,
          data: dataLines.join('\n'),
          id: currentId,
        ));
      }

      await controller.close();
    } on DioException catch (e) {
      controller.addError(apiClient.classifyDioException(e));
      await controller.close();
    } catch (e) {
      controller.addError(e);
      await controller.close();
    }
  }
}
