import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/features/common/ask_controller.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/today/today_providers.dart';

export 'package:desk_agent/core/diet_writes.dart' show dietRepositoryProvider;

/// The clock the diet's pages read "today" from; a fixed one in tests.
final dietClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// The owner's diet for today, read from personal-agent (`GET /diet/day`):
/// what was eaten, what's planned, and how it sits against the target.
final dietDayProvider = FutureProvider.autoDispose<DietDay>((ref) {
  ref.watch(dietWritesProvider);
  watchAreas(ref, [PaArea.diet]);
  final today = ref.watch(dietClockProvider)();
  return ref.watch(dietRepositoryProvider).day(dayKey(today));
});

/// How many days the menu shows, today included.
const dietMenuDays = 7;

/// The menu from today for [dietMenuDays] days (`GET /diet/menu`).
final dietMenuProvider =
    FutureProvider.autoDispose<List<DietMenuEntry>>((ref) {
  ref.watch(dietWritesProvider);
  watchAreas(ref, [PaArea.diet]);
  final n = ref.watch(dietClockProvider)();
  final today = DateTime(n.year, n.month, n.day);
  return ref.watch(dietRepositoryProvider).menu(
        dayKey(today),
        dayKey(today.add(const Duration(days: dietMenuDays - 1))),
      );
});

/// The own meals (recipes), sorted by PA.
final ownMealsProvider = FutureProvider.autoDispose<List<DietOwnMeal>>((ref) {
  ref.watch(dietWritesProvider);
  watchAreas(ref, [PaArea.diet]);
  return ref.watch(dietRepositoryProvider).ownMeals();
});

/// Every target, newest `from` first, as PA serves them.
final dietTargetsProvider =
    FutureProvider.autoDispose<List<DietTarget>>((ref) {
  watchAreas(ref, [PaArea.diet]);
  return ref.watch(dietRepositoryProvider).targets();
});

/// The target in force on [day] ("2026-12-31"): the newest that began by
/// then; null without one.
DietTarget? targetOn(List<DietTarget> targets, String day) {
  DietTarget? best;
  for (final t in targets) {
    if (t.from.compareTo(day) > 0) continue;
    if (best == null || t.from.compareTo(best.from) > 0) best = t;
  }
  return best;
}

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

/// Jedzenie's field (A19): each line a new diet conversation, answered under
/// the field. autoDispose: it lives while Jedzenie is shown, pages opened
/// beside the rail included, and a switch of section drops the answer.
final dietAskControllerProvider =
    StateNotifierProvider.autoDispose<QuickAskController, QuickAskState>((ref) {
  return QuickAskController(
    ref.watch(chatRepositoryProvider),
    subject: UtteranceSubject.diet,
  );
});

void dietChanged(WidgetRef ref) => dietChangedBy(ref.invalidate);
