import 'package:pa_core/core/models/conversation_summary.dart';

/// Why a summary could not be had.
enum SummaryFailure {
  /// No such conversation, no turns, or the bounds are not among its turns
  /// (`404 not_found`).
  notFound,

  /// Asked with `write=0` and none is kept (`404 no_summary`).
  noSummary,

  /// The summary role is off in personal-agent (`503 summary_unavailable`).
  unavailable,

  /// The model failed; nothing was kept (`502 summary_failed`).
  failed,

  /// personal-agent has no summary route: a server older than its
  /// ADR-CORE-140 (a `404` without an error envelope).
  unsupported,

  /// Anything else: PA not reachable, not configured, another status.
  other,
}

class ConversationSummaryException implements Exception {
  const ConversationSummaryException(this.failure, this.message);

  final SummaryFailure failure;

  /// The server's own message when it sent one, else a technical one.
  final String message;

  @override
  String toString() => message;
}

/// The summaries personal-agent writes of a conversation or of a joined span
/// of it (its ADR-CORE-140), read through `GET /conversations/{id}/summary`.
abstract class ConversationSummaries {
  /// The summary of the conversation [conversationId], or of its turns from
  /// [fromEventId] to [toEventId] (either may be null). With [write] PA
  /// writes one when none is kept or the kept one is stale (3 to 6 s the
  /// first time); without it PA returns only what it keeps, current or not.
  /// Throws a [ConversationSummaryException].
  Future<ConversationSummary> summary(
    String conversationId, {
    String? fromEventId,
    String? toEventId,
    bool write = true,
  });
}
