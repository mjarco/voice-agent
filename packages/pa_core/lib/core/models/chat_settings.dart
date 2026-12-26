/// The owner's configuration of one chat (personal-agent's ADR-CHAT-159): the
/// tool groups it offers and the owner's instructions added to its prompt.
/// A chat is Dzień (`day`), Jedzenie (`diet`) or one matter's.
class ChatSettings {
  const ChatSettings({
    required this.subject,
    this.matterId,
    this.isDefault = true,
    this.groups = const [],
    this.defaultGroups = const [],
    this.prompt = '',
    this.maxPrompt = 4000,
    this.updatedAt,
    this.toolGroups = const [],
  });

  /// `day`, `diet` or `matter`.
  final String subject;
  final String? matterId;

  /// The chat offers its default tools; [groups] then equals [defaultGroups].
  final bool isDefault;

  /// The ids of the groups the chat offers now.
  final List<String> groups;

  /// The groups the chat offers with no configuration.
  final List<String> defaultGroups;
  final String prompt;
  final int maxPrompt;
  final DateTime? updatedAt;

  /// Every tool group, in the order a screen lists them.
  final List<ToolGroup> toolGroups;

  factory ChatSettings.fromMap(Map<String, dynamic> m) => ChatSettings(
    subject: m['subject'] as String? ?? 'day',
    matterId: m['matter_id'] as String?,
    isDefault: m['default'] != false,
    groups: _strings(m['groups']),
    defaultGroups: _strings(m['default_groups']),
    prompt: m['prompt'] as String? ?? '',
    maxPrompt: (m['max_prompt'] as num?)?.toInt() ?? 4000,
    updatedAt: DateTime.tryParse(m['updated_at'] as String? ?? '')?.toLocal(),
    toolGroups: [
      for (final g in (m['tool_groups'] as List? ?? const []))
        if (g is Map<String, dynamic>) ToolGroup.fromMap(g),
    ],
  );
}

/// A set of tools turned on or off for a chat as one checkbox.
class ToolGroup {
  const ToolGroup({
    required this.id,
    required this.label,
    this.tools = const [],
  });

  final String id;
  final String label;
  final List<String> tools;

  factory ToolGroup.fromMap(Map<String, dynamic> m) => ToolGroup(
    id: m['id'] as String? ?? '',
    label: m['label'] as String? ?? '',
    tools: _strings(m['tools']),
  );
}

List<String> _strings(Object? v) =>
    v is List ? v.whereType<String>().toList() : const [];
