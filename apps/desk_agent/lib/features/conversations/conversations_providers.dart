import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/data/api_chat_repository.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final _sseClientProvider = Provider<SseClient>((ref) {
  return SseClient(apiClient: ref.watch(apiClientProvider));
});

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  return ApiChatRepository(
    apiClient: ref.watch(apiClientProvider),
    sseClient: ref.watch(_sseClientProvider),
  );
});

/// The owner's recent conversations with the agent, read from personal-agent
/// (`GET /conversations`). Read-only in this slice (A3 D9); opening a
/// conversation's turns and chatting come later. Refetched on refresh and
/// whenever the client changes.
final conversationsProvider =
    FutureProvider.autoDispose<List<Conversation>>((ref) {
  return ref.watch(chatRepositoryProvider).listConversations();
});

/// The turns of one conversation, read from personal-agent
/// (`GET /conversations/<id>/events`). Read-only in this slice (A3 D13);
/// composing and streaming a reply come later.
final conversationEventsProvider = FutureProvider.autoDispose
    .family<List<ConversationEvent>, String>((ref, conversationId) {
  return ref.watch(chatRepositoryProvider).getEvents(conversationId);
});

/// A human title for a conversation: its first message, else a label for the
/// subject it was held in.
String conversationTitle(Conversation c) {
  final preview = c.firstMessagePreview?.trim();
  if (preview != null && preview.isNotEmpty) return preview;
  return switch (c.subject) {
    'matter' => 'Rozmowa o sprawie',
    'diet' => 'Rozmowa o jedzeniu',
    _ => 'Rozmowa ogólna', // PA's day subject, the general one (A18 D4)
  };
}
