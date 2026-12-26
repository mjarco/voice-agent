import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/providers/recently_opened_provider.dart';
import 'package:voice_agent/core/providers/agent_turns_provider.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';
import 'package:pa_core/features/today/data/api_day_story_repository.dart';
import 'package:pa_core/features/today/data/api_today_repository.dart';
import 'package:pa_core/features/today/domain/day_story_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:voice_agent/features/today/presentation/day_story_notifier.dart';
import 'package:voice_agent/features/today/presentation/today_notifier.dart';

final todayRepositoryProvider = Provider<TodayRepository>(
  (ref) => ApiTodayRepository(ref.watch(apiClientProvider)),
);

final todayNotifierProvider =
    StateNotifierProvider<TodayNotifier, TodayState>((ref) {
  final notifier = TodayNotifier(ref.watch(todayRepositoryProvider), ref);
  // A turn answered, spoken or typed, may have logged a meal or ticked a
  // task: read the day again.
  ref.listen<int>(agentTurnsProvider, (_, _) => notifier.refresh());
  // So may a sentence about what moved, or its undo.
  ref.listen<int>(progressChangesProvider, (_, _) => notifier.refresh());
  return notifier;
});

/// "Ostatnio ruszone": what moved in the last week, read again with the day.
/// Empty when it cannot be read or personal-agent is older, so Dziś shows no
/// block.
final recentlyMovedProvider = FutureProvider<List<MovedRow>>((ref) async {
  final view = ref.watch(todayNotifierProvider.select((s) => s.view));
  if (view == null) return const [];
  try {
    return await ref.watch(progressPortProvider).moved();
  } on ProgressException {
    return const [];
  }
});

/// "Ostatnio otwierane", read again with the day and after each opening PA
/// took. What was read stays when it cannot be read now.
final recentlyOpenedProvider = FutureProvider<List<OpenedRow>>((ref) async {
  ref.watch(todayNotifierProvider.select((s) => s.view));
  ref.watch(openingsChangesProvider);
  return await ref.watch(openingsPortProvider)?.recent() ?? const [];
});

final dayStoryRepositoryProvider = Provider<DayStoryRepository>(
  (ref) => ApiDayStoryRepository(ref.watch(apiClientProvider)),
);

/// A day's story (ADR-NET-010), read again after every answered turn, which
/// may have queued an utterance or changed the day.
final dayStoryProvider = StateNotifierProvider.autoDispose
    .family<DayStoryNotifier, DayStoryState, DayStoryKey>((ref, key) {
  final turns = ref.read(agentTurnsProvider.notifier);
  final notifier = DayStoryNotifier(
    ref.watch(dayStoryRepositoryProvider),
    key,
    onSettled: () => turns.state++,
  );
  ref.listen<int>(agentTurnsProvider, (_, _) => notifier.refresh());
  return notifier;
});
