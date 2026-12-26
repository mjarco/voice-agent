import 'package:pa_core/core/models/chat_settings.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';

/// An in-memory [ChatSettingsRepository]: every chat starts with its default
/// groups; [saves] records each save.
class FakeChatSettingsRepository implements ChatSettingsRepository {
  FakeChatSettingsRepository({
    this.defaults = const ['matters', 'matter_files', 'tasks'],
  });

  final List<String> defaults;
  final saves = <String>[];
  final _kept = <String, ChatSettings>{};
  Object? error;

  static const toolGroups = [
    ToolGroup(id: 'matters', label: 'Sprawy', tools: ['get_matter']),
    ToolGroup(
      id: 'matter_files',
      label: 'Pliki spraw',
      tools: ['read_matter_file'],
    ),
    ToolGroup(id: 'tasks', label: 'Zadania i rutyny', tools: ['add_task']),
    ToolGroup(id: 'health', label: 'Zdrowie z zegarka', tools: ['get_health']),
  ];

  static String _key(ChatRef chat) => switch (chat) {
    DayChat() => 'day',
    DietChat() => 'diet',
    MatterChat(:final matterId) => 'matter:$matterId',
  };

  ChatSettings _default(ChatRef chat) => ChatSettings(
    subject: _key(chat).split(':').first,
    matterId: chat is MatterChat ? chat.matterId : null,
    groups: defaults,
    defaultGroups: defaults,
    toolGroups: toolGroups,
  );

  @override
  Future<ChatSettings> fetch(ChatRef chat) async {
    if (error != null) throw error!;
    return _kept[_key(chat)] ?? _default(chat);
  }

  @override
  Future<ChatSettings> save(
    ChatRef chat, {
    List<String>? groups,
    String prompt = '',
  }) async {
    if (error != null) throw error!;
    saves.add('${_key(chat)} groups=${groups?.join(',')} prompt=$prompt');
    final d = _default(chat);
    return _kept[_key(chat)] = ChatSettings(
      subject: d.subject,
      matterId: d.matterId,
      isDefault: groups == null,
      groups: groups ?? defaults,
      defaultGroups: defaults,
      prompt: prompt,
      updatedAt: DateTime(2026, 12, 26, 12),
      toolGroups: toolGroups,
    );
  }
}
