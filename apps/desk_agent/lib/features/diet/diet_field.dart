import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';

import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/ask_controller.dart';
import 'package:desk_agent/features/common/meal_action_card.dart';
import 'package:desk_agent/features/common/message_text.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';

/// The field at the top of Jedzenie (A19): what the owner ate or wants to
/// eat goes to the diet agent, each line in a new diet conversation (the
/// phone's field on the diet sends there too, ADR-NET-009). The reply stands
/// under the field, with the card of a meal it logged (A13 D6), so the owner
/// stays on the day and sees it change (A19 D2). "Rozmawiaj dalej" opens that
/// conversation beside the rail, in Jedzenie, and Back returns to the day
/// (A19 D3).
class DietField extends ConsumerStatefulWidget {
  const DietField({super.key});

  @override
  ConsumerState<DietField> createState() => _DietFieldState();
}

class _DietFieldState extends ConsumerState<DietField> {
  final _field = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _field.text.trim();
    if (text.isEmpty) return;
    ref.read(dietAskControllerProvider.notifier).ask(text);
    _field.clear();
    _focus.requestFocus();
  }

  void _stop() {
    ref.read(dietAskControllerProvider.notifier).stop();
    _focus.requestFocus();
  }

  /// Goes on with the answered line in its thread, beside the rail in
  /// Jedzenie (A23's page request). The answer leaves the field, as in the
  /// popover (A15 D3); the day is read again when the thread closes.
  void _continue(QuickAnswered answer) {
    final container = ProviderScope.containerOf(context, listen: false);
    final now = DateTime.now();
    requestPage(
      ref,
      ConversationPageRequest(
        Conversation(
          conversationId: answer.conversationId,
          sessionId: answer.sessionId,
          status: ConversationStatus.open,
          createdAt: now,
          lastEventAt: now,
          eventCount: 2,
          firstMessagePreview: answer.question,
          subject: 'diet',
        ),
        onClosed: () => dietChangedBy(container.invalidate),
      ),
    );
    ref.read(dietAskControllerProvider.notifier).reset();
  }

  @override
  Widget build(BuildContext context) {
    final ask = ref.watch(dietAskControllerProvider);
    ref.listen<QuickAskState>(dietAskControllerProvider, (prev, next) {
      // A stop or an error puts the line back in the field.
      if (next is QuickAskError && _field.text.isEmpty) {
        _field.value = TextEditingValue(
          text: next.pending,
          selection: TextSelection.collapsed(offset: next.pending.length),
        );
      }
      // A reply that logged a meal changed the day shown below (A13 D6).
      if (next is QuickAnswered && mealsLogged(next.actions).isNotEmpty) {
        ref.read(dietWritesProvider.notifier).state++;
      }
    });
    final sending = ask is QuickSending;

    return ShortcutScope(
      // Esc stops an answer in flight, as in a thread (A24 D1).
      stopAnswer: () {
        if (!sending) return false;
        _stop();
        return true;
      },
      // ⌘L the cursor here, ⌘⇧C the answer under the field (A24 D3).
      onFocusField: _focus.requestFocus,
      lastAnswer: () => switch (ref.read(dietAskControllerProvider)) {
        QuickAnswered(:final reply) => messageForCopy(reply, markdown: true),
        _ => null,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                // A semantics node of its own, so VoiceOver reads the day
                // beside it (A18 D6).
                child: Semantics(
                  container: true,
                  child: TextField(
                    key: const Key('diet-field'),
                    controller: _field,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => sending ? null : _send(),
                    // Enter sends without dropping the cursor (A15 D7).
                    onEditingComplete: () {},
                    decoration: const InputDecoration(
                      hintText: 'Co zjadłeś albo chcesz zjeść? Napisz…  (⌘L)',
                      prefixIcon: Icon(Icons.restaurant_outlined, size: 20),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (sending)
                IconButton.filledTonal(
                  key: const Key('diet-field-stop'),
                  tooltip: 'Zatrzymaj',
                  onPressed: _stop,
                  icon: const Icon(Icons.stop_rounded),
                )
              else
                IconButton.filled(
                  key: const Key('diet-field-send'),
                  tooltip: 'Wyślij',
                  onPressed: _send,
                  icon: const Icon(Icons.send),
                ),
            ],
          ),
          if (ask is! QuickIdle)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _Answer(
                state: ask,
                onContinue: _continue,
                onDismiss: () =>
                    ref.read(dietAskControllerProvider.notifier).reset(),
              ),
            ),
        ],
      ),
    );
  }
}

/// The answer under the field: the line sent, then the agent's reply with
/// the meal cards, or why it failed.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.state,
    required this.onContinue,
    required this.onDismiss,
  });

  final QuickAskState state;
  final void Function(QuickAnswered answer) onContinue;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    final close = IconButton(
      key: const Key('diet-answer-close'),
      tooltip: 'Zamknij odpowiedź',
      visualDensity: VisualDensity.compact,
      icon: const Icon(Icons.close, size: 18),
      onPressed: onDismiss,
    );
    final Widget body = switch (state) {
      QuickIdle() => const SizedBox.shrink(),
      QuickSending(:final pending, :final progress) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(pending, style: muted),
          const SizedBox(height: 8),
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Text(progress ?? 'Wysyłam…', style: theme.textTheme.bodySmall),
            ],
          ),
        ],
      ),
      QuickAnswered(:final question, :final reply, :final actions) &&
          final answer =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(question, style: muted)),
                close,
              ],
            ),
            // The reply scrolls in its own box, so the day stays in view.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Selects with the mouse, rendered as markdown, as in a
                    // thread (A18 D2).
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
                  key: const Key('diet-answer-continue'),
                  onPressed: () => onContinue(answer),
                  icon: const Icon(Icons.forum_outlined, size: 16),
                  label: const Text('Rozmawiaj dalej'),
                ),
                const Spacer(),
                // Copies the answer (A18 D3).
                CopyMessageButton(
                  key: const Key('diet-answer-copy'),
                  text: reply,
                  markdown: true,
                ),
              ],
            ),
          ],
        ),
      QuickAskError(:final message) => Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          close,
        ],
      ),
    };
    return Card(
      key: const Key('diet-answer'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: body,
      ),
    );
  }
}
