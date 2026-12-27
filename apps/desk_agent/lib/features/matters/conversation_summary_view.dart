import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/chat/domain/conversation_summaries.dart';

import 'package:desk_agent/features/matters/matters_providers.dart';

/// The open row of a conversation in a matter's history (A22): the short
/// summary personal-agent keeps of the joined span (its ADR-CORE-140), then
/// [actions] ("Przejdź do wątku").
///
/// A current summary on the link is shown as it is. With none, or a stale
/// one, PA is asked to write it; a stale one is shown meanwhile. Whatever
/// goes wrong, the row still offers its actions: a PA without summaries, the
/// role switched off, the model failing.
class ConversationSummaryView extends ConsumerWidget {
  const ConversationSummaryView({
    super.key,
    required this.link,
    this.actions = const [],
  });

  final MatterLink link;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = link.summary;
    final id = link.id;
    final List<Widget> body;
    if (kept != null && kept.current) {
      body = [_text(context, id, kept.text)];
    } else {
      final span = spanOf(link);
      final asked = ref.watch(conversationSummaryProvider(span));
      body = asked.when(
        // Keeps what it shows while it reads again (a change notice, ⌘R).
        skipLoadingOnReload: true,
        loading: () => [
          if (kept != null) _text(context, id, kept.text, stale: true),
          _Note(
            key: Key('matter-summary-writing-$id'),
            busy: true,
            text: kept == null
                ? 'Piszę podsumowanie…'
                : 'Rozmowa toczyła się dalej, piszę nowe podsumowanie…',
          ),
        ],
        data: (s) => [_text(context, id, s.text)],
        error: (e, _) => [
          if (kept != null) _text(context, id, kept.text, stale: true),
          _failure(ref, e, span),
        ],
      );
    }
    // A node of its own, so VoiceOver reads the summary under its row and
    // not merged into the card's title (D14; A18 D5's lesson).
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(104, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...body,
            if (actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 8, children: actions),
              ),
          ],
        ),
      ),
    );
  }

  Widget _text(
    BuildContext context,
    String id,
    String text, {
    bool stale = false,
  }) {
    final theme = Theme.of(context);
    return SelectionArea(
      child: Text(
        text,
        key: Key('matter-summary-$id'),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: stale ? theme.colorScheme.onSurfaceVariant : null,
        ),
      ),
    );
  }

  Widget _failure(WidgetRef ref, Object e, SummarySpan span) {
    final key = Key('matter-summary-error-${link.id}');
    final failure = e is ConversationSummaryException
        ? e.failure
        : SummaryFailure.other;
    final text = switch (failure) {
      SummaryFailure.unsupported =>
        'Ta wersja personal-agent nie pisze podsumowań rozmów.',
      SummaryFailure.unavailable =>
        'Podsumowania rozmów są wyłączone w personal-agent.',
      SummaryFailure.notFound =>
        'Nie ma czego podsumować: tej rozmowy albo jej części już nie ma.',
      SummaryFailure.noSummary ||
      SummaryFailure.failed ||
      SummaryFailure.other => 'Nie udało się napisać podsumowania: $e',
    };
    final retry = switch (failure) {
      SummaryFailure.failed ||
      SummaryFailure.other ||
      SummaryFailure.noSummary => true,
      _ => false,
    };
    return _Note(
      key: key,
      text: text,
      action: retry
          ? TextButton(
              key: Key('matter-summary-retry-${link.id}'),
              onPressed: () =>
                  ref.invalidate(conversationSummaryProvider(span)),
              child: const Text('Ponów'),
            )
          : null,
    );
  }
}

/// A small line under the summary: writing, or why there is none.
class _Note extends StatelessWidget {
  const _Note({super.key, required this.text, this.busy = false, this.action});

  final String text;
  final bool busy;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          if (busy) ...[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
