import 'dart:convert';

import 'package:pa_core/core/models/conversation_summary.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/chat/domain/conversation_summaries.dart';

/// `ApiClient`-backed [ConversationSummaries] over personal-agent's
/// `GET /conversations/{id}/summary`.
class ApiConversationSummaries implements ConversationSummaries {
  ApiConversationSummaries(this._api);

  final ApiClient _api;

  @override
  Future<ConversationSummary> summary(
    String conversationId, {
    String? fromEventId,
    String? toEventId,
    bool write = true,
  }) async {
    final query = <String, dynamic>{
      if (fromEventId != null && fromEventId.isNotEmpty)
        'from_event_id': fromEventId,
      if (toEventId != null && toEventId.isNotEmpty) 'to_event_id': toEventId,
      if (!write) 'write': '0',
    };
    final result = await _api.get(
      '/conversations/${Uri.encodeComponent(conversationId)}/summary',
      queryParameters: query.isEmpty ? null : query,
    );
    if (result is! ApiSuccess) throw summaryFailure(result);
    final body = result.body;
    final json = body == null ? null : _decode(body);
    final data = json is Map<String, dynamic> ? json['data'] : null;
    if (data is! Map<String, dynamic>) {
      throw const ConversationSummaryException(
        SummaryFailure.other,
        'Missing data envelope',
      );
    }
    final summary = ConversationSummary.fromMap(data);
    if (summary.text.isEmpty) {
      throw const ConversationSummaryException(
        SummaryFailure.other,
        'Empty summary',
      );
    }
    return summary;
  }
}

/// The exception for a failed summary call, by the error envelope's code
/// (personal-agent's ADR-CORE-140). A `404` with no envelope is a server
/// without the route.
ConversationSummaryException summaryFailure(ApiResult result) {
  final (int? status, String? body, String fallback) = switch (result) {
    ApiPermanentFailure(:final statusCode, :final message, :final body) => (
        statusCode,
        body,
        'Server error $statusCode: $message',
      ),
    ApiTransientFailure(:final statusCode, :final body, :final reason) => (
        statusCode,
        body,
        reason,
      ),
    ApiNotConfigured() => (null, null, 'API not configured'),
    ApiSuccess() => (null, null, 'Unexpected success'),
  };
  final error = _errorOf(body);
  final code = error?['code'];
  final message = error?['message'];
  final text = message is String && message.isNotEmpty ? message : fallback;
  final failure = switch ((status, code)) {
    (404, 'not_found') => SummaryFailure.notFound,
    (404, 'no_summary') => SummaryFailure.noSummary,
    (404, null) => SummaryFailure.unsupported,
    (503, 'summary_unavailable') => SummaryFailure.unavailable,
    (502, 'summary_failed') => SummaryFailure.failed,
    _ => SummaryFailure.other,
  };
  return ConversationSummaryException(failure, text);
}

dynamic _decode(String body) {
  try {
    return jsonDecode(body);
  } on FormatException {
    return null;
  }
}

Map<String, dynamic>? _errorOf(String? body) {
  if (body == null || body.isEmpty) return null;
  final json = _decode(body);
  if (json is! Map<String, dynamic>) return null;
  final error = json['error'];
  return error is Map<String, dynamic> ? error : null;
}
