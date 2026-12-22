import 'package:flutter/material.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';

/// One shopping proposal from a conversation ("add" or "bought"), with
/// accept and skip while it waits: on Zakupy and under the reply that made it
/// (A12). The phone's `ShoppingProposalCard`, in the desk's Polish.
class ShoppingProposalCard extends StatelessWidget {
  const ShoppingProposalCard({
    super.key,
    required this.row,
    required this.onAccept,
    required this.onSkip,
  });

  final ShoppingProposalRow row;
  final VoidCallback onAccept;
  final VoidCallback onSkip;

  static const _ask = {'add': 'Dodać do zakupów: ', 'bought': 'Odhaczyć: '};
  static const _accept = {'add': 'Dodaj', 'bought': 'Odhacz'};
  static const _accepted = {'add': 'dodane', 'bought': 'odhaczone'};
  static const _states = {'skipped': 'pominięte', 'expired': 'wygasło'};

  String get _stateLabel {
    final p = row.proposal;
    if (p.state == 'accepted') return _accepted[p.kind] ?? p.state;
    return _states[p.state] ?? p.state;
  }

  /// `pa_core` words the note in English for the phone; the desk says it in
  /// Polish.
  String? get _note {
    final note = row.note;
    if (note == null) return null;
    if (!row.canAccept) return 'Tej rzeczy nie ma już na liście.';
    const failed = 'Failed: ';
    return note.startsWith(failed)
        ? 'Nie udało się: ${note.substring(failed.length)}'
        : note;
  }

  @override
  Widget build(BuildContext context) {
    final p = row.proposal;
    final theme = Theme.of(context);
    final note = _note;
    return Card(
      key: Key('shopping-proposal-${p.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.add_shopping_cart,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('${_ask[p.kind] ?? ''}${p.text}')),
              ],
            ),
            if (!p.isWaiting)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Text(
                  _stateLabel,
                  key: Key('shopping-proposal-state-${p.id}'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  note,
                  key: Key('shopping-proposal-note-${p.id}'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            if (p.isWaiting)
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: Key('shopping-proposal-skip-${p.id}'),
                    onPressed: row.answering ? null : onSkip,
                    child: const Text('Pomiń'),
                  ),
                  if (row.canAccept) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      key: Key('shopping-proposal-accept-${p.id}'),
                      onPressed: row.answering ? null : onAccept,
                      child: Text(_accept[p.kind] ?? 'Przyjmij'),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
