import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

/// The turns of one conversation, read from personal-agent. Read-only in this
/// slice (A3 D13); composing a message and streaming a reply come later. Pushed
/// over the shell from the Rozmowy list, so it carries its own AppBar.
class ConversationDetailScreen extends ConsumerWidget {
  const ConversationDetailScreen({super.key, required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(conversationEventsProvider(conversation.conversationId));
    return Scaffold(
      appBar: AppBar(
        title: Text(conversationTitle(conversation),
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Odśwież',
            icon: events.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: events.isLoading
                ? null
                : () =>
                    ref.invalidate(conversationEventsProvider(conversation.conversationId)),
          ),
        ],
      ),
      body: events.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => SectionError(
          message: '$e',
          onRetry: () =>
              ref.invalidate(conversationEventsProvider(conversation.conversationId)),
        ),
        data: (turns) => _Turns(turns: turns),
      ),
    );
  }
}

class _Turns extends StatelessWidget {
  const _Turns({required this.turns});

  final List<ConversationEvent> turns;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (turns.isEmpty) {
      return Center(
        child: Text('Brak wiadomości.',
            style: theme.textTheme.bodyLarge
                ?.copyWith(color: theme.colorScheme.outline)),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [for (final t in turns) _Bubble(event: t)],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.event});

  final ConversationEvent event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = event.role == EventRole.user;
    final color = mine
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.surfaceContainerHighest;
    final onColor = mine
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment:
              mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(event.content,
                style: theme.textTheme.bodyMedium?.copyWith(color: onColor)),
            const SizedBox(height: 4),
            Text(_time(event.occurredAt ?? event.receivedAt),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: onColor.withValues(alpha: 0.7))),
          ],
        ),
      ),
    );
  }

  String _time(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final sameDay =
        l.year == now.year && l.month == now.month && l.day == now.day;
    String two(int n) => n.toString().padLeft(2, '0');
    final hm = '${two(l.hour)}:${two(l.minute)}';
    if (sameDay) return hm;
    return '${l.year}-${two(l.month)}-${two(l.day)} $hm';
  }
}
