import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/data/api_diet_repository.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/diet_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/today/today_providers.dart';

/// The diet's reads and writes. A write made in the desk is sent as
/// `source: phone`, `pa_core`'s value: personal-agent knows no `desk` source,
/// and adding one changes its API (A13 D2, as A10 D2 and A12 D2).
final dietRepositoryProvider = Provider<DietRepository>((ref) {
  return ApiDietRepository(ref.watch(apiClientProvider));
});

/// The clock the diet's pages read "today" from; a fixed one in tests.
final dietClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// The owner's diet for today, read from personal-agent (`GET /diet/day`):
/// what was eaten, what's planned, and how it sits against the target.
final dietDayProvider = FutureProvider.autoDispose<DietDay>((ref) {
  final today = ref.watch(dietClockProvider)();
  return ref.watch(dietRepositoryProvider).day(dayKey(today));
});

/// How many days the menu shows, today included.
const dietMenuDays = 7;

/// The menu from today for [dietMenuDays] days (`GET /diet/menu`).
final dietMenuProvider =
    FutureProvider.autoDispose<List<DietMenuEntry>>((ref) {
  final n = ref.watch(dietClockProvider)();
  final today = DateTime(n.year, n.month, n.day);
  return ref.watch(dietRepositoryProvider).menu(
        dayKey(today),
        dayKey(today.add(const Duration(days: dietMenuDays - 1))),
      );
});

/// The own meals (recipes), sorted by PA.
final ownMealsProvider = FutureProvider.autoDispose<List<DietOwnMeal>>((ref) {
  return ref.watch(dietRepositoryProvider).ownMeals();
});

/// Every target, newest `from` first, as PA serves them.
final dietTargetsProvider =
    FutureProvider.autoDispose<List<DietTarget>>((ref) {
  return ref.watch(dietRepositoryProvider).targets();
});

/// After any diet write: the day, the menu, the recipes, the targets and Dziś
/// (whose day line counts the meals) are read again. [invalidate] is a
/// `WidgetRef`'s or, for a message that outlives its page, the container's.
void dietChangedBy(void Function(ProviderOrFamily) invalidate) {
  for (final p in <ProviderOrFamily>[
    dietDayProvider,
    dietMenuProvider,
    ownMealsProvider,
    dietTargetsProvider,
    todayProvider,
  ]) {
    invalidate(p);
  }
}

void dietChanged(WidgetRef ref) => dietChangedBy(ref.invalidate);
