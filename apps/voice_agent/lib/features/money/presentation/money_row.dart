import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/features/money/presentation/money_providers.dart';
import 'package:voice_agent/features/money/presentation/money_words.dart';

/// The ledger's line on Dziś: how many movements wait for a word, and "+" for
/// one paid in cash. No amounts: Dziś is seen by whoever is near. Nothing
/// while the ledger cannot be read or has no account.
class MoneyRow extends ConsumerWidget {
  const MoneyRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(moneyProvider).valueOrNull;
    if (view == null || view.accounts.isEmpty) return const SizedBox.shrink();
    final n = view.rows.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Finanse'),
        GlassList(
          children: [
            ListTile(
              key: const Key('today-money'),
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(
                n == 0
                    ? 'Nic do doprecyzowania'
                    : '${movementsCount(n)} do doprecyzowania',
              ),
              trailing: IconButton(
                key: const Key('today-money-add'),
                icon: const Icon(Icons.add),
                tooltip: 'Dodaj ruch',
                onPressed: () => context.push('/money/new'),
              ),
              onTap: () => context.push('/money'),
            ),
          ],
        ),
      ],
    );
  }
}
