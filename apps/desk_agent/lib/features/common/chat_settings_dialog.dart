import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/chat_settings.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';

import 'package:desk_agent/core/chat_settings_provider.dart';

/// Opens the configuration of one chat (personal-agent's ADR-CHAT-159): a
/// checkbox per tool group and the owner's instructions added to its prompt.
/// True when it was saved.
Future<bool> showChatSettings(
  BuildContext context, {
  required ChatRef chat,
  required String title,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => ChatSettingsDialog(chat: chat, title: title),
  );
  return saved ?? false;
}

class ChatSettingsDialog extends ConsumerStatefulWidget {
  const ChatSettingsDialog({super.key, required this.chat, required this.title});

  final ChatRef chat;
  final String title;

  @override
  ConsumerState<ChatSettingsDialog> createState() => _ChatSettingsDialogState();
}

class _ChatSettingsDialogState extends ConsumerState<ChatSettingsDialog> {
  ChatSettings? _settings;
  Set<String> _groups = {};
  final _prompt = TextEditingController();
  String? _error;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await ref.read(chatSettingsRepositoryProvider).fetch(widget.chat);
      if (!mounted) return;
      setState(() {
        _settings = s;
        _groups = s.groups.toSet();
        _prompt.text = s.prompt;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// The chosen groups, in the catalog's order; null when they are the
  /// chat's default, so the chat follows the default as it changes.
  List<String>? _chosen(ChatSettings s) {
    final chosen = [for (final g in s.toolGroups) if (_groups.contains(g.id)) g.id];
    final defaults = s.defaultGroups.toSet();
    if (chosen.length == defaults.length && chosen.every(defaults.contains)) return null;
    return chosen;
  }

  Future<void> _save() async {
    final s = _settings;
    if (s == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(chatSettingsRepositoryProvider).save(
            widget.chat,
            groups: _chosen(s),
            prompt: _prompt.text.trim(),
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 520,
        child: s == null
            ? (_error == null
                ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
                : Text(_error!, key: const Key('chat-settings-error')))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Narzędzia', style: theme.textTheme.titleSmall),
                    for (final g in s.toolGroups)
                      CheckboxListTile(
                        key: Key('chat-group-${g.id}'),
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        value: _groups.contains(g.id),
                        title: Text(g.label),
                        subtitle: Text(g.tools.join(', '),
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        onChanged: (on) => setState(() {
                          on == true ? _groups.add(g.id) : _groups.remove(g.id);
                        }),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const Key('chat-groups-default'),
                        onPressed: () => setState(() => _groups = s.defaultGroups.toSet()),
                        child: const Text('Domyślne narzędzia'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('chat-prompt'),
                      controller: _prompt,
                      minLines: 4,
                      maxLines: 12,
                      maxLength: s.maxPrompt,
                      decoration: const InputDecoration(
                        labelText: 'Instrukcje dla agenta',
                        hintText: 'Co agent ma wiedzieć i jak ma prowadzić tę rozmowę',
                        alignLabelWithHint: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (_error != null)
                      Text(_error!,
                          key: const Key('chat-settings-error'),
                          style: TextStyle(color: theme.colorScheme.error)),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('chat-settings-save'),
          onPressed: s == null || _saving ? null : _save,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}
