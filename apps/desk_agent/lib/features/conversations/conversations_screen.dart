import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversation_starter.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

/// Rozmowy — the owner's recent conversations with the agent, read from
/// personal-agent (A3 D9); opening one continues it (A3 D16). A9: it also
/// starts a conversation another section asks for ([conversationRequestProvider]).
class ConversationsScreen extends ConsumerWidget {
  const ConversationsScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    // A request from another section (A9: a triage's "Porozmawiaj"): start
    // the conversation here, then open it.
    final request = ref.watch(conversationRequestProvider);
    if (request != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(conversationRequestProvider.notifier).state = null;
        ref.read(conversationStarterProvider.notifier).start(request);
      });
    }
    ref.listen<StartState>(conversationStarterProvider, (_, next) {
      switch (next) {
        case Started(:final conversation):
          ref.read(conversationStarterProvider.notifier).reset();
          ref.invalidate(conversationsProvider);
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ConversationDetailScreen(conversation: conversation),
          ));
        case StartFailed(:final message):
          ref.read(conversationStarterProvider.notifier).reset();
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(message)));
        default:
      }
    });
    final starting = ref.watch(conversationStarterProvider) is Starting;

    final conversations = ref.watch(conversationsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Rozmowy',
          onRefresh: () => ref.invalidate(conversationsProvider),
          busy: conversations.isLoading,
        ),
        const Divider(height: 1),
        if (starting) ...[
          const LinearProgressIndicator(),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: Text('Zaczynam rozmowę o sprawie…'),
          ),
        ],
        Expanded(
          child: conversations.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(conversationsProvider),
            ),
            data: (items) => _ConversationsBody(items: items),
          ),
        ),
      ],
    );
  }
}

class _ConversationsBody extends StatelessWidget {
  const _ConversationsBody({required this.items});

  final List<Conversation> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forum_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Brak rozmów.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [for (final c in items) _ConversationCard(conversation: c)],
    );
  }
}

class _ConversationCard extends StatelessWidget {
  const _ConversationCard({required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = conversation;
    final title = conversationTitle(c);
    final voice = c.channel == 'voice';
    final muted = c.status == ConversationStatus.closed;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ConversationDetailScreen(conversation: c),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(voice ? Icons.mic_none : Icons.keyboard_outlined,
                size: 20, color: theme.colorScheme.outline),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: muted ? theme.colorScheme.outline : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _meta(c),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  String _meta(Conversation c) {
    final parts = <String>[
      _when(c.lastEventAt ?? c.createdAt),
      '${c.eventCount} ${c.eventCount == 1 ? 'wiadomość' : 'wiadomości'}',
    ];
    if (c.onMatter && (c.matterTitle?.isNotEmpty ?? false)) {
      parts.add(c.matterTitle!);
    }
    if (c.status == ConversationStatus.closed) parts.add('zamknięta');
    return parts.join(' · ');
  }

  /// `HH:MM` for today, else `YYYY-MM-DD`.
  String _when(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final sameDay = l.year == now.year && l.month == now.month && l.day == now.day;
    String two(int n) => n.toString().padLeft(2, '0');
    if (sameDay) return '${two(l.hour)}:${two(l.minute)}';
    return '${l.year}-${two(l.month)}-${two(l.day)}';
  }
}
