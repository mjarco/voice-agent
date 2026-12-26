import 'package:pa_core/core/models/chat_settings.dart';

/// A failed read or write of a chat's configuration; [message] can be shown.
class ChatSettingsException implements Exception {
  ChatSettingsException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Which chat: Dzień, Jedzenie, or a matter's by its id.
sealed class ChatRef {
  const ChatRef();
}

class DayChat extends ChatRef {
  const DayChat();
}

class DietChat extends ChatRef {
  const DietChat();
}

class MatterChat extends ChatRef {
  const MatterChat(this.matterId);
  final String matterId;
}

/// The owner's configuration of each chat (personal-agent's ADR-CHAT-159).
abstract class ChatSettingsRepository {
  Future<ChatSettings> fetch(ChatRef chat);

  /// Replaces the whole configuration: [groups] null goes back to the chat's
  /// default tools, [prompt] "" leaves no instructions.
  Future<ChatSettings> save(
    ChatRef chat, {
    List<String>? groups,
    String prompt = '',
  });
}
