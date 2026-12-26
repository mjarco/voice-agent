import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/chat_settings/data/api_chat_settings_repository.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// The owner's configuration of each chat (personal-agent's ADR-CHAT-159),
/// in `core` so a matter's page and Ustawienia both reach it.
final chatSettingsRepositoryProvider = Provider<ChatSettingsRepository>((ref) {
  return ApiChatSettingsRepository(ref.watch(apiClientProvider));
});
