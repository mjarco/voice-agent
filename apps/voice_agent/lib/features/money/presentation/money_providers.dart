import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/data/api_money_repository.dart';
import 'package:pa_core/features/money/domain/money.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';
import 'package:voice_agent/core/providers/pa_changes_provider.dart';

final moneyRepositoryProvider = Provider<MoneyRepository>(
  (ref) => ApiMoneyRepository(ref.watch(apiClientProvider)),
);

/// What the phone shows of the household ledger (ADR-API-155 of
/// personal-agent): the movements with something to settle, and the accounts
/// and categories to settle them with.
class MoneyView {
  const MoneyView({
    required this.toSettle,
    required this.accounts,
    required this.categories,
  });

  final List<MoneyMovement> toSettle;
  final List<MoneyAccount> accounts;
  final List<MoneyCategory> categories;

  /// The movements with each offered own transfer once: its other half is in
  /// the list too, and settling one settles both.
  List<MoneyMovement> get rows {
    final said = <int>{};
    return [
      for (final m in toSettle)
        if (!said.contains(m.id))
          () {
            if (m.pair case final p?) said.add(p);
            return m;
          }(),
    ];
  }

  MoneyMovement? movement(int? id) {
    for (final m in toSettle) {
      if (m.id == id) return m;
    }
    return null;
  }

  MoneyAccount? account(int? id) {
    for (final a in accounts) {
      if (a.id == id) return a;
    }
    return null;
  }
}

/// Read again when personal-agent says the finances changed, and after the
/// phone's own writes; what was read stays meanwhile.
final moneyProvider = FutureProvider<MoneyView>((ref) async {
  // Here and not in a widget: the line on Dziś leaves the tree when it is
  // scrolled away, and would miss the notice.
  ref.listen(paChangeProvider, (_, change) {
    if (change?.touches('finance') ?? false) ref.invalidateSelf();
  });
  final repo = ref.watch(moneyRepositoryProvider);
  final (toSettle, accounts, categories) = await (
    repo.movements(const MovementsQuery(clarify: true)),
    repo.accounts(),
    repo.categories(),
  ).wait;
  return MoneyView(
    toSettle: toSettle,
    accounts: accounts,
    categories: categories,
  );
});
