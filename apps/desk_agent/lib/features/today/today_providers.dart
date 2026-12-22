import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/day_story.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/features/today/data/api_day_story_repository.dart';
import 'package:pa_core/features/today/data/api_today_repository.dart';
import 'package:pa_core/features/today/domain/day_story_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/diet_writes.dart';

final todayRepositoryProvider = Provider<TodayRepository>((ref) {
  return ApiTodayRepository(ref.watch(apiClientProvider));
});

/// The owner's day, read from personal-agent. Refetched on refresh, whenever
/// the client (address/token) changes, and after a diet change made outside
/// Jedzenie (A13 D6: its day line counts the meals).
final todayProvider = FutureProvider.autoDispose<TodayView>((ref) {
  ref.watch(dietWritesProvider);
  return ref.watch(todayRepositoryProvider).fetchToday();
});

final dayStoryRepositoryProvider = Provider<DayStoryRepository>((ref) {
  return ApiDayStoryRepository(ref.watch(apiClientProvider));
});

/// The words put aside for the evening, waiting to be settled (A9): the day
/// story's `pending`, read without its narration (which costs a model call).
/// Empty when it cannot be read, so Dziś simply shows no card.
final eveningPendingProvider =
    FutureProvider.autoDispose<List<PendingUtterance>>((ref) async {
  final now = DateTime.now();
  final day = '${now.year}-${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';
  try {
    final story =
        await ref.watch(dayStoryRepositoryProvider).fetch(day, narrate: false);
    return story.pending;
  } on Object {
    return const [];
  }
});
