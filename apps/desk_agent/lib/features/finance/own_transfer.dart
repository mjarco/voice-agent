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
    final small = theme.textTheme.bodySmall;
    Widget half(MoneyMovement h, String sign) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_name(h.accountId)),
          Text(
            '$sign${amountOf(h)}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(dayTime(h.at), style: small),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            o == null
                ? 'To może być przelew własny. Druga połowa jest na innym '
                      'koncie.'
                : 'To może być przelew własny:',
          ),
          if (from != null && to != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                half(from, '−'),
                const Icon(Icons.arrow_forward, size: 20),
                half(to, '+'),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: Key('movement-join-${m.id}'),
              onPressed: _busy ? null : _join,
              icon: const Icon(Icons.link, size: 20),
              label: const Text('Połącz'),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Połączone nie liczą się do wydatków ani wpływów; można je '
            'rozłączyć w Ruchach.',
            style: small,
          ),
        ],
      ),
    );
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    final m = widget.movement;
    // Another question may stand here once the write is done.
    final onDone = widget.onDone;
    final repo = ref.read(moneyRepositoryProvider);
    late MoneyMovement made;
    final ok = await runMoneyWrite(context, () async {
      made = await repo.join(m.id, m.pair!);
      return 'Przelew własny: ${movementAmount(made)}';
    }, undo: () => repo.split(made.id));
    if (mounted && !ok) setState(() => _busy = false);
    if (ok) onDone?.call();
  }
}
