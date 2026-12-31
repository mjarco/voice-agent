import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';

/// "Money out at one bank, the same in at another": one click makes the two
/// one own transfer, and Cofnij takes it back. Nothing is joined unasked.
class OwnTransferOffer extends ConsumerStatefulWidget {
  const OwnTransferOffer({
    super.key,
    required this.movement,
    required this.other,
    required this.accounts,
    this.onDone,
  });

  final MoneyMovement movement;

  /// The other half; null when it is not in the list shown.
  final MoneyMovement? other;
  final List<MoneyAccount> accounts;
  final VoidCallback? onDone;

  @override
  ConsumerState<OwnTransferOffer> createState() => _OwnTransferOfferState();
}

class _OwnTransferOfferState extends ConsumerState<OwnTransferOffer> {
  /// A second click would meet a pair joined already.
  bool _busy = false;

  String _name(int? id) {
    for (final a in widget.accounts) {
      if (a.id == id) return a.name;
    }
    return '?';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = widget.movement;
    final o = widget.other;
    final (from, to) = m.kind == 'income' ? (o, m) : (m, o);
    final where = o == null
        ? 'Druga połowa jest na innym koncie.'
        : '${_name(from!.accountId)} → ${_name(to!.accountId)}; '
              'druga połowa: ${dayTime(o.at)}.';
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(Icons.swap_horiz),
          const SizedBox(width: 10),
          Expanded(child: Text('To może być przelew własny. $where')),
          const SizedBox(width: 8),
          FilledButton.tonal(
            key: Key('movement-join-${m.id}'),
            onPressed: _busy ? null : () async {
              setState(() => _busy = true);
              final repo = ref.read(moneyRepositoryProvider);
              late MoneyMovement made;
              final ok = await runMoneyWrite(context, () async {
                made = await repo.join(m.id, m.pair!);
                return 'Przelew własny: ${movementAmount(made)}';
              }, undo: () => repo.split(made.id));
              if (mounted && !ok) setState(() => _busy = false);
              if (ok) widget.onDone?.call();
            },
            child: const Text('Połącz'),
          ),
        ],
      ),
    );
  }
}
