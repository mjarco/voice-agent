import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/finance/data/api_finance_repository.dart';
import 'package:pa_core/features/finance/domain/finance.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final financeRepositoryProvider = Provider<FinanceRepository>(
  (ref) => ApiFinanceRepository(ref.watch(apiClientProvider)),
);

/// The ledger valued day by day (`GET /finance`).
final financeReportProvider = FutureProvider.autoDispose<FinanceReport>(
  (ref) => ref.watch(financeRepositoryProvider).report(),
);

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
