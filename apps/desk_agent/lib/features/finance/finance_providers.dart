import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/finance/data/api_finance_repository.dart';
import 'package:pa_core/features/finance/data/api_gem_repository.dart';
import 'package:pa_core/features/finance/domain/finance.dart';
import 'package:pa_core/features/finance/domain/gem.dart';
import 'package:pa_core/features/money/data/api_money_repository.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/api_client_provider.dart';

final financeRepositoryProvider = Provider<FinanceRepository>(
  (ref) => ApiFinanceRepository(ref.watch(apiClientProvider)),
);

/// The ledger valued day by day (`GET /finance`).
final financeReportProvider = FutureProvider.autoDispose<FinanceReport>((ref) {
  watchAreas(ref, [PaArea.finance]);
  return ref.watch(financeRepositoryProvider).report();
});

/// The ranges of the header, as the web page's presets.
enum FinancePreset {
  month('Miesiąc', 1),
  quarter('3 mies.', 3),
  half('6 mies.', 6),
  year('Ten rok', 0),
  all('Całość', null);

  const FinancePreset(this.label, this.months);
  final String label;

  /// Back from the last day; 0 is from the 1st of January, null everything.
  final int? months;

  FinanceRange range(FinanceReport r) => switch (months) {
    null => const FinanceRange(),
    final m => FinanceRange.back(r.asOf, m, start: r.start),
  };
}

/// The range shown; kept while the app runs.
final financePresetProvider = StateProvider<FinancePreset>(
  (ref) => FinancePreset.all,
);

/// The views of Finanse, the header's switch.
enum FinanceView {
  investments('Inwestycje'),
  gem('GEM'),
  clarify('Do doprecyzowania'),
  movements('Ruchy'),
  budget('Budżet');

  const FinanceView(this.label);
  final String label;
}

/// The view shown; kept while the app runs.
final financeViewProvider = StateProvider<FinanceView>(
  (ref) => FinanceView.investments,
);

final gemRepositoryProvider = Provider<GemRepository>(
  (ref) => ApiGemRepository(ref.watch(apiClientProvider)),
);

/// GEM: the rule, its last signal and the accounts against it.
final gemReportProvider = FutureProvider.autoDispose<GemReport>((ref) {
  watchAreas(ref, [PaArea.finance]);
  return ref.watch(gemRepositoryProvider).report();
});

final moneyRepositoryProvider = Provider<MoneyRepository>(
  (ref) => ApiMoneyRepository(ref.watch(apiClientProvider)),
);

final moneyAccountsProvider = FutureProvider.autoDispose<List<MoneyAccount>>((
  ref,
) {
  watchAreas(ref, [PaArea.finance]);
  return ref.watch(moneyRepositoryProvider).accounts();
});

final moneyCategoriesProvider = FutureProvider.autoDispose<List<MoneyCategory>>(
  (ref) {
    watchAreas(ref, [PaArea.finance]);
    return ref.watch(moneyRepositoryProvider).categories();
  },
);

/// "Do doprecyzowania": the movements with something to settle.
final clarifyMovementsProvider =
    FutureProvider.autoDispose<List<MoneyMovement>>((ref) {
      watchAreas(ref, [PaArea.finance]);
      return ref
          .watch(moneyRepositoryProvider)
          .movements(const MovementsQuery(clarify: true));
    });

/// The month of Ruchy and Budżet, its 1st day; kept while the app runs.
final moneyMonthProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month);
});

/// Whether Ruchy shows the own transfers.
final movementsTransfersProvider = StateProvider<bool>((ref) => true);

/// Ruchy's filters: an account's id and a state, null for all.
final movementsAccountProvider = StateProvider<int?>((ref) => null);
final movementsStateProvider = StateProvider<String?>((ref) => null);

final movementsProvider = FutureProvider.autoDispose<List<MoneyMovement>>((
  ref,
) {
  watchAreas(ref, [PaArea.finance]);
  return ref
      .watch(moneyRepositoryProvider)
      .movements(
        MovementsQuery.month(
          ref.watch(moneyMonthProvider),
          accountId: ref.watch(movementsAccountProvider),
          state: ref.watch(movementsStateProvider),
        ),
      );
});

final budgetProvider = FutureProvider.autoDispose<Budget>((ref) {
  watchAreas(ref, [PaArea.finance]);
  return ref
      .watch(moneyRepositoryProvider)
      .budget(ref.watch(moneyMonthProvider));
});

/// The month's movements under no filter, for Budżet's newest ones.
final monthMovementsProvider = FutureProvider.autoDispose<List<MoneyMovement>>((
  ref,
) {
  watchAreas(ref, [PaArea.finance]);
  return ref
      .watch(moneyRepositoryProvider)
      .movements(MovementsQuery.month(ref.watch(moneyMonthProvider)));
});

/// The movement Ruchy opens on, asked for by another view; taken once.
final movementAskedProvider = StateProvider<int?>((ref) => null);

/// After a write to the ledger: everything that shows it reads again.
void moneyChangedBy(void Function(ProviderOrFamily) invalidate) {
  invalidate(clarifyMovementsProvider);
  invalidate(movementsProvider);
  invalidate(monthMovementsProvider);
  invalidate(budgetProvider);
  invalidate(moneyAccountsProvider);
  invalidate(moneyCategoriesProvider);
}
