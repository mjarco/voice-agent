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
