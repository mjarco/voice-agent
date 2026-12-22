import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agent_action.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';

import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/features/common/meal_action_card.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/shopping_proposal_card.dart';
import 'package:desk_agent/features/conversations/conversation_chat_controller.dart';
import 'package:desk_agent/features/conversations/conversation_proposals_controller.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

/// The turns of one conversation, read from personal-agent, with a compose bar
/// to continue it: the message streams to the agent and the reply lands as a
/// new turn (A3 D13 read-only, D16 interactive). A shopping proposal the
/// conversation made stands as a card under its reply, with accept and skip
/// (A12 D3); a meal a reply logged stands as a card under it, with Popraw and
/// Cofnij (A13 D6). Pushed over the shell, so it carries its own AppBar.
class ConversationDetailScreen extends ConsumerStatefulWidget {
  const ConversationDetailScreen({super.key, required this.conversation});

  final Conversation conversation;

  @override
  ConsumerState<ConversationDetailScreen> createState() =>
      _ConversationDetailScreenState();
}

class _ConversationDetailScreenState
    extends ConsumerState<ConversationDetailScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  String get _id => widget.conversation.conversationId;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    ref
        .read(conversationChatControllerProvider(_id).notifier)
        .send(widget.conversation, text);
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(conversationEventsProvider(_id));
    final send = ref.watch(conversationChatControllerProvider(_id));
    final proposals = ref.watch(conversationProposalsControllerProvider(_id));

    // New turns or a change in the send state scroll the list to the newest.
    ref.listen(conversationEventsProvider(_id), (_, _) => _scrollToBottom());
    ref.listen(conversationChatControllerProvider(_id), (prev, next) {
      // A reply that logged a meal changed the diet: Jedzenie and Dziś read
      // it again (A13 D6).
      if (prev is ChatSending &&
          next is ChatIdle &&
          mealsLogged(ref
                  .read(conversationChatControllerProvider(_id).notifier)
                  .lastActions)
              .isNotEmpty) {
        ref.read(dietWritesProvider.notifier).state++;
      }
      if (next is ChatSendError) {
        _input.text = next.pending;
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(next.message)));
      }
    });

    final sending = send is ChatSending;
    return Scaffold(
      appBar: AppBar(
        title: Text(conversationTitle(widget.conversation),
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
                : () {
                    ref.invalidate(conversationEventsProvider(_id));
                    ref
                        .read(conversationProposalsControllerProvider(_id)
                            .notifier)
                        .load();
                  },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: events.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => SectionError(
                message: '$e',
                onRetry: () => ref.invalidate(conversationEventsProvider(_id)),
              ),
              data: (turns) => _Turns(
                turns: turns,
                send: send,
                controller: _scroll,
                proposals: proposals,
                onAnswer: (id, {required accept}) => ref
                    .read(conversationProposalsControllerProvider(_id)
                        .notifier)
                    .answer(id, accept: accept),
                actionsOf: ref
                    .read(conversationChatControllerProvider(_id).notifier)
                    .actionsOf,
              ),
            ),
          ),
          _Composer(
            controller: _input,
            sending: sending,
            onSend: _send,
          ),
        ],
      ),
    );
  }
}

class _Turns extends StatelessWidget {
  const _Turns({
    required this.turns,
    required this.send,
    required this.controller,
    this.proposals = const [],
    this.onAnswer,
    this.actionsOf,
  });

  final List<ConversationEvent> turns;
  final ChatSendState send;
  final ScrollController controller;
  final List<ShoppingProposalRow> proposals;
  final void Function(String id, {required bool accept})? onAnswer;

  /// The actions of a reply, for the meal cards under it.
  final List<AgentAction> Function(String eventId)? actionsOf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = send;
    if (turns.isEmpty && current is! ChatSending) {
      return Center(
        child: Text('Brak wiadomości.',
            style: theme.textTheme.bodyLarge
                ?.copyWith(color: theme.colorScheme.outline)),
      );
    }
    final cards = proposalsByAnchor(turns, proposals);
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      children: [
        for (final t in turns) ...[
          _Bubble(
            mine: t.role == EventRole.user,
            text: t.content,
            time: _time(t.occurredAt ?? t.receivedAt),
          ),
          for (final row in cards[t.eventId] ?? const <ShoppingProposalRow>[])
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ShoppingProposalCard(
                  row: row,
                  onAccept: () => onAnswer?.call(row.proposal.id, accept: true),
                  onSkip: () => onAnswer?.call(row.proposal.id, accept: false),
                ),
              ),
            ),
          if (t.role == EventRole.agent && actionsOf != null)
            for (final a in mealsLogged(actionsOf!(t.eventId)))
              Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: MealActionCard(action: a),
                ),
              ),
        ],
        if (current is ChatSending) ...[
          _Bubble(mine: true, text: current.pending, time: null, faded: true),
          _ProgressBubble(label: current.progress ?? 'Agent odpowiada…'),
        ],
      ],
    );
  }

  String _time(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final sameDay =
        l.year == now.year && l.month == now.month && l.day == now.day;
    String two(int n) => n.toString().padLeft(2, '0');
    final hm = '${two(l.hour)}:${two(l.minute)}';
    return sameDay ? hm : '${l.year}-${two(l.month)}-${two(l.day)} $hm';
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.mine,
    required this.text,
    required this.time,
    this.faded = false,
  });

  final bool mine;
  final String text;
  final String? time;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = mine
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.surfaceContainerHighest;
    final onColor = mine
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    return Opacity(
      opacity: faded ? 0.6 : 1,
      child: Align(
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
              Text(text,
                  style: theme.textTheme.bodyMedium?.copyWith(color: onColor)),
              if (time != null) ...[
                const SizedBox(height: 4),
                Text(time!,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: onColor.withValues(alpha: 0.7))),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressBubble extends StatelessWidget {
  const _ProgressBubble({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 10),
            Text(label, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 5,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              decoration: const InputDecoration(
                hintText: 'Napisz wiadomość…',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 10),
          IconButton.filled(
            tooltip: 'Wyślij',
            onPressed: sending ? null : onSend,
            icon: const Icon(Icons.send),
          ),
        ],
      ),
    );
  }
}
