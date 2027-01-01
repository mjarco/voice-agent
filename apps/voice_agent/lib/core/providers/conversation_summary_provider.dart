import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation_summary.dart';

/// Asks personal-agent for the summary of a conversation, or of its joined
/// part (ADR-CORE-140 there); it writes one when none is kept or the kept one
/// is stale, in 3 to 6 s. In core, as a matter's page shows the summaries of
/// the chat feature and features do not import each other (ADR-ARCH-003); the
/// app binds it. Null without a binding: no summary is offered.
typedef SummarizeConversation =
    Future<ConversationSummary> Function(
      String conversationId, {
      String? fromEventId,
      String? toEventId,
    });

final summarizeConversationProvider = Provider<SummarizeConversation?>(
  (ref) => null,
);
