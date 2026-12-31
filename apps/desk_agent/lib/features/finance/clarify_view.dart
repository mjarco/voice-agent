import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/finance/finance_chart.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';
import 'package:desk_agent/features/finance/movement_form.dart';
import 'package:desk_agent/features/finance/own_transfer.dart';

/// "Do doprecyzowania": the movements read from the bank's notifications
/// that leave something open, newest first, each with what it said and the
/// controls that settle it. Zapisz confirms it, so it leaves the list.
class ClarifyView extends ConsumerWidget {
  const ClarifyView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final movements = ref.watch(clarifyMovementsProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories = ref.watch(moneyCategoriesProvider);
    void retry() => moneyChangedBy(ref.invalidate);
    final error = movements.error ?? accounts.error ?? categories.error;
    if (error != null) return SectionError(message: '$error', onRetry: retry);
    final (ms, accs, cs) = (
      movements.valueOrNull,
      accounts.valueOrNull,
      categories.valueOrNull,
    );
    if (ms == null || accs == null || cs == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (ms.isEmpty) {
      return Center(
        child: Text(
          'Nic do doprecyzowania: każdy ruch ma rodzaj, konto i kategorię.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Text(
          '${movementsCount(ms.length)} do doprecyzowania. Zapisz potwierdza '
          'ruch; Duplikat odkłada go poza budżet.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        for (final m in ms)
          ClarifyCard(
            key: ValueKey('clarify-${m.id}'),
            movement: m,
            other: ms.where((o) => o.id == m.pair).firstOrNull,
            accounts: accs,
            categories: cs,
          ),
      ],
    );
  }
}

/// One movement to settle.
class ClarifyCard extends ConsumerWidget {
  const ClarifyCard({
    super.key,
    required this.movement,
    this.other,
    required this.accounts,
    required this.categories,
  });

  final MoneyMovement movement;

  /// The other half of an own transfer, when it is in the list too.
  final MoneyMovement? other;
  final List<MoneyAccount> accounts;
  final List<MoneyCategory> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final m = movement;
    final repo = ref.read(moneyRepositoryProvider);
    final amountColor = switch (m.kind) {
      'expense' => colors.down,
      'income' => colors.up,
      _ => null,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  movementAmount(m),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: amountColor,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    [
                      dayTime(m.at),
                      kindLabel(m.kind),
                      if (m.method.isNotEmpty) m.method,
                    ].join(' · '),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            if (m.raw.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SelectableText(m.raw, style: theme.textTheme.bodySmall),
              ),
            if (m.pair != null)
              OwnTransferOffer(movement: m, other: other, accounts: accounts),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                style: theme.textTheme.bodyMedium,
                children: [
                  const TextSpan(text: 'Do ustalenia: '),
                  TextSpan(
                    text: m.clarify.map(clarifyLabel).join(', '),
                    style: TextStyle(
                      color: theme.colorScheme.tertiary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            MovementForm(
              key: ValueKey('clarify-form-${m.id}'),
              movement: m,
              accounts: accounts,
              categories: categories,
              onSave: (edit) => runMoneyWrite(context, () async {
                await repo.correct(m, edit);
                return 'Zapisane: ${movementAmount(m)}, ${dayTime(m.at)}';
              }),
              onDuplicate: () => runMoneyWrite(context, () async {
                await repo.correct(m, const MovementEdit(duplicate: true));
                return 'Odłożone jako duplikat: ${movementAmount(m)}';
              }),
              onDelete: () async {
                if (!await confirmRemove(
                  context,
                  'ruch ${movementAmount(m)}',
                )) {
                  return false;
                }
                if (!context.mounted) return false;
                return runMoneyWrite(context, () async {
                  await repo.remove(m.id);
                  return 'Usunięty: ${movementAmount(m)}';
                });
              },
            ),
          ],
        ),
      ),
    );
  }
}
