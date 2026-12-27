import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/today.dart';

import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/core/menu_bar/menu_bar_presence.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/common/meal_action_card.dart';
import 'package:desk_agent/features/common/message_text.dart';
import 'package:desk_agent/features/menu_bar/quick_ask_controller.dart';
import 'package:desk_agent/features/today/today_providers.dart';

/// The small window under the menu-bar icon (A4): the day's status at the top,
/// a quick question to personal-agent with its reply, and a way into the full
/// window. The mic button is a placeholder until voice lands (A5).
class MenuBarPopover extends ConsumerStatefulWidget {
  const MenuBarPopover({super.key});

  @override
  ConsumerState<MenuBarPopover> createState() => _MenuBarPopoverState();
}

class _MenuBarPopoverState extends ConsumerState<MenuBarPopover> {
  final _field = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // The field takes the cursor each time the popover opens. `autofocus`
    // alone does not: the full window, kept alive behind it (A15 D6), may
    // still hold the focus (A15 D7).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _field.text.trim();
    if (text.isEmpty) return;
    ref.read(quickAskControllerProvider.notifier).ask(text);
    _field.clear();
    _focus.requestFocus();
  }

  /// Goes on with the answered question in the full window: Rozmowy opens
  /// that very conversation, ready for the next message (A15 D3).
  void _continue(QuickAnswered answer) {
    final now = DateTime.now();
    // In the tab shown, or a new one when that one has an unsaved edit
    // (Z2 D11).
    final tab = ref.read(deskTabsProvider).showSection(DeskSection.rozmowy);
    tab.read(openConversationProvider.notifier).state = Conversation(
      conversationId: answer.conversationId,
      sessionId: answer.sessionId,
      status: ConversationStatus.open,
      createdAt: now,
      lastEventAt: now,
      eventCount: 2,
      firstMessagePreview: answer.question,
    );
    ref.read(menuBarPresenceProvider).openFull();
    ref.read(quickAskControllerProvider.notifier).reset();
  }

  @override
  Widget build(BuildContext context) {
    final day = ref.watch(todayProvider);
    final attention = day.asData?.value.attention ?? const TodayAttention();
    final ask = ref.watch(quickAskControllerProvider);

    // When an error restores the typed text, put it back in the field.
    ref.listen<QuickAskState>(quickAskControllerProvider, (prev, next) {
      if (next is QuickAskError && _field.text.isEmpty) {
        _field.text = next.pending;
      }
      // A reply that logged a meal changed the day (A13 D6).
      if (next is QuickAnswered && mealsLogged(next.actions).isNotEmpty) {
        ref.read(dietWritesProvider.notifier).state++;
      }
    });

    final sending = ask is QuickSending;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(attention: attention),
              const SizedBox(height: 8),
              _StatusLine(day: day, attention: attention),
              const Divider(height: 20),
              Expanded(child: _Answer(state: ask, onContinue: _continue)),
              const SizedBox(height: 8),
              _Composer(
                field: _field,
                focus: _focus,
                sending: sending,
                onSend: _send,
                onStop: () =>
                    ref.read(quickAskControllerProvider.notifier).stop(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => ref.read(menuBarPresenceProvider).openFull(),
                  icon: const Icon(Icons.open_in_full, size: 16),
                  label: const Text('Otwórz pełny widok'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.attention});

  final TodayAttention attention;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          attention.isOrange ? Icons.circle : Icons.circle_outlined,
          size: 14,
          color: attention.isOrange
              ? const Color(0xFFFF9500) // macOS systemOrange
              : theme.colorScheme.outline,
        ),
        const SizedBox(width: 8),
        Text('desk-agent', style: theme.textTheme.titleMedium),
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.day, required this.attention});

  final AsyncValue<TodayView> day;
  final TodayAttention attention;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (text, muted) = switch (day) {
      AsyncLoading() => ('Wczytuję dzień…', true),
      AsyncError() => ('Nie udało się odczytać dnia.', true),
      _ => attention.isOrange
          ? (attention.line, false)
          : ('Dzień jest spokojny.', true),
    };
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: muted
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.onSurface,
        fontWeight: muted ? FontWeight.normal : FontWeight.w600,
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({required this.state, required this.onContinue});

  final QuickAskState state;
  final void Function(QuickAnswered answer) onContinue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    switch (state) {
      case QuickIdle():
        return Center(
          child: Text(
            'Zapytaj o cokolwiek.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        );
      case QuickSending(:final pending, :final progress):
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Bubble(text: pending, mine: true),
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(progress ?? 'Wysyłam…',
                    style: theme.textTheme.bodySmall),
              ],
            ),
          ],
        );
      case QuickAnswered(:final reply, :final actions) && final answer:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Selects with the mouse, rendered as markdown, as in
                    // a thread (A18 D2).
                    SelectionArea(
                      child: MessageText(text: reply, markdown: true),
                    ),
                    for (final a in mealsLogged(actions))
                      MealActionCard(action: a),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  key: const Key('quick-continue'),
                  onPressed: () => onContinue(answer),
                  icon: const Icon(Icons.forum_outlined, size: 16),
                  label: const Text('Rozmawiaj dalej'),
                ),
                const Spacer(),
                // Copies the answer (A18 D3).
                CopyMessageButton(
                  key: const Key('quick-copy'),
                  text: reply,
                  markdown: true,
                ),
              ],
            ),
          ],
        );
      case QuickAskError(:final message):
        return Center(
          child: Text(
            message,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.error),
          ),
        );
    }
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine});

  final String text;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: mine
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text, style: theme.textTheme.bodyMedium),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.field,
    required this.focus,
    required this.sending,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController field;
  final FocusNode focus;
  final bool sending;
  final VoidCallback onSend;

  /// Stops the answer in flight (A15 D2); the send button turns into it.
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        IconButton(
          // Voice lands in A5; the button marks its place.
          onPressed: null,
          tooltip: 'Dyktowanie — wkrótce',
          icon: const Icon(Icons.mic_none_outlined),
        ),
        Expanded(
          child: TextField(
            controller: field,
            focusNode: focus,
            autofocus: true,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => sending ? null : onSend(),
            // Enter sends without dropping the cursor (A15 D7).
            onEditingComplete: () {},
            decoration: const InputDecoration(
              hintText: 'Napisz do agenta…',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (sending)
          IconButton.filledTonal(
            key: const Key('quick-stop'),
            tooltip: 'Zatrzymaj',
            onPressed: onStop,
            icon: const Icon(Icons.stop_rounded),
          )
        else
          IconButton.filled(
            onPressed: onSend,
            icon: const Icon(Icons.send),
          ),
      ],
    );
  }
}
