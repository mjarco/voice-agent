import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/data/api_chat_repository.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final _sseClientProvider = Provider<SseClient>((ref) {
  return SseClient(apiClient: ref.watch(apiClientProvider));
});

/// The chat with personal-agent (`POST /chat`, the conversations' reads), in
/// `core` so a field outside Rozmowy (the popover's, Jedzenie's, A19) asks
/// through it without importing Rozmowy.
final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  return ApiChatRepository(
    apiClient: ref.watch(apiClientProvider),
    sseClient: ref.watch(_sseClientProvider),
  );
});
