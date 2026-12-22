import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/pin_writer_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/conversations/conversation_chat_controller.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/conversations/pin_message_dialog.dart';

/// The turns of one conversation, read from personal-agent, with a compose bar
/// to continue it: the message streams to the agent and the reply lands as a
/// new turn (A3 D13 read-only, D16 interactive). Pushed over the shell, so it
/// carries its own AppBar.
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

  /// Agent messages pinned in this sitting (A14 D3). PA's pins are the
  /// record; a reopened thread starts empty, as the phone's.
  final Set<String> _pinned = {};

  /// Messages whose pin flow runs (its dialog open too), so a second click
  /// starts none.
  final Set<String> _flows = {};

  /// Messages waiting for PA (the proposal, the save): their button spins.
  final Set<String> _pinning = {};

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

  /// Pins an agent's message: PA proposes a name, the owner confirms it, PA
  /// copies the message into the pin (`POST /pins` {conversation_id,
  /// event_id, name}).
  Future<void> _pin(ConversationEvent event) async {
    final id = event.eventId;
    if (_pinned.contains(id) || !_flows.add(id)) return;
    try {
      await _pinFlow(event);
    } finally {
      _flows.remove(id);
    }
  }

  Future<void> _pinFlow(ConversationEvent event) async {
    setState(() => _pinning.add(event.eventId));
    final writer = ref.read(deskPinWriterProvider);
    final messenger = ScaffoldMessenger.of(context);
    var proposal = '';
    try {
      proposal =
          (await writer.suggestPin(event.conversationId, event.eventId)).name;
    } catch (_) {
      // No proposal: the owner types the name.
    }
    if (!mounted) return;
    setState(() => _pinning.remove(event.eventId));
    final name = await showDialog<String>(
      context: context,
      builder: (_) => PinMessageDialog(proposal: proposal),
    );
    if (!mounted || name == null) return;
    setState(() => _pinning.add(event.eventId));
    try {
      final created = await writer.createPin(PinCreateRequest(
        conversationId: event.conversationId,
        eventId: event.eventId,
        name: name,
      ));
      if (!mounted) return;
      setState(() {
        _pinning.remove(event.eventId);
        _pinned.add(event.eventId);
      });
      final navigator = Navigator.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Przypięto jako „${created.pin.pinName}”'),
          persist: false,
          action: SnackBarAction(
            label: 'Pinezki',
            onPressed: () {
              ref.read(selectedSectionProvider.notifier).state =
                  DeskSection.pinezki;
              navigator.popUntil((route) => route.isFirst);
            },
          ),
        ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _pinning.remove(event.eventId));
      final reason = e is PinsException ? e.message : '$e';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Nie przypięto: $reason')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(conversationEventsProvider(_id));
    final send = ref.watch(conversationChatControllerProvider(_id));

    // New turns or a change in the send state scroll the list to the newest.
    ref.listen(conversationEventsProvider(_id), (_, _) => _scrollToBottom());
    ref.listen(conversationChatControllerProvider(_id), (_, next) {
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
                : () => ref.invalidate(conversationEventsProvider(_id)),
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
                pinned: _pinned,
                pinning: _pinning,
                onPin: _pin,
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
    this.pinned = const {},
    this.pinning = const {},
    this.onPin,
  });

  final List<ConversationEvent> turns;
  final ChatSendState send;
  final ScrollController controller;
  final Set<String> pinned;
  final Set<String> pinning;
  final void Function(ConversationEvent event)? onPin;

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
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      children: [
        for (final t in turns)
          _Bubble(
            mine: t.role == EventRole.user,
            text: t.content,
            time: _time(t.occurredAt ?? t.receivedAt),
            pin: t.role == EventRole.agent && onPin != null
                ? _PinAction(
                    eventId: t.eventId,
                    pinned: pinned.contains(t.eventId),
                    busy: pinning.contains(t.eventId),
                    onPin: () => onPin!(t),
                  )
                : null,
          ),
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
    this.pin,
  });

  final bool mine;
  final String text;
  final String? time;
  final bool faded;

  /// The pin button under an agent's message (A14 D3).
  final Widget? pin;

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
              ?pin,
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

/// Pins an agent's message: an outlined pin, a spinner while it is pinned, a
/// filled pin once it is (A14 D3).
class _PinAction extends StatelessWidget {
  const _PinAction({
    required this.eventId,
    required this.pinned,
    required this.busy,
    required this.onPin,
  });

  final String eventId;
  final bool pinned;
  final bool busy;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (busy) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      key: Key('pin-message-$eventId'),
      tooltip: pinned ? 'Przypięta' : 'Przypnij jako pinezkę',
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      color: pinned ? theme.colorScheme.primary : theme.colorScheme.outline,
      icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
      onPressed: pinned ? null : onPin,
    );
  }
}
