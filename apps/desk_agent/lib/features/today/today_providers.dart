import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/day_story.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/features/agenda/data/api_agenda_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:pa_core/features/today/data/api_day_story_repository.dart';
import 'package:pa_core/features/today/data/api_today_repository.dart';
import 'package:pa_core/features/today/domain/day_story_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/core/openings/openings_providers.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';

final todayRepositoryProvider = Provider<TodayRepository>((ref) {
  return ApiTodayRepository(ref.watch(apiClientProvider));
});

/// The hour of "teraz" on Dziś.
final todayClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// The owner's day, read from personal-agent. Refetched on refresh, whenever
/// the client (address/token) changes, and after a diet change made outside
/// Jedzenie (A13 D6: its day line counts the meals).
final todayProvider = FutureProvider.autoDispose<TodayView>((ref) {
  ref.watch(dietWritesProvider);
  ref.watch(progressChangesProvider);
  watchAreas(ref, [PaArea.matters, PaArea.commitments, PaArea.calendar, PaArea.diet, PaArea.shopping, PaArea.today, PaArea.health]);
  return ref.watch(todayRepositoryProvider).fetchToday();
});

/// "Ostatnio ruszone": what moved in the last week, read again with the day.
/// Empty when it cannot be read or personal-agent is older, so Dziś shows no
/// card.
final recentlyMovedProvider = FutureProvider.autoDispose<List<MovedRow>>((
  ref,
) async {
  ref.watch(todayProvider);
  try {
    return await ref.watch(deskProgressPortProvider).moved();
  } on Object {
    return const [];
  }
});

/// "Ostatnio otwierane", read again with the day and after each opening PA
/// took. What was read stays when it cannot be read now.
final recentlyOpenedProvider = FutureProvider.autoDispose<List<OpenedRow>>((
  ref,
) {
  ref.watch(todayProvider);
  ref.watch(openingsChangesProvider);
  watchAreas(ref, [PaArea.openings]);
  return ref.watch(deskOpeningsPortProvider).recent();
});

final dayStoryRepositoryProvider = Provider<DayStoryRepository>((ref) {
  return ApiDayStoryRepository(ref.watch(apiClientProvider));
});

/// The words put aside for the evening, waiting to be settled (A9): the day
/// story's `pending`, read without its narration (which costs a model call).
/// Empty when it cannot be read, so Dziś simply shows no card.
final eveningPendingProvider =
    FutureProvider.autoDispose<List<PendingUtterance>>((ref) async {
  // Waiting utterances live with the conversations (pending_utterances).
  // Not "today": reading the story may write it, and its notice would
  // read it again.
  watchAreas(ref, const [PaArea.conversations]);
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

/// The agenda's reader, for Dziś's matters ([todayMattersProvider]). Its own
/// provider, since features do not import each other (Agenda has one too).
final todayAgendaRepositoryProvider = Provider<AgendaRepository>((ref) {
  return ApiAgendaRepository(ref.watch(apiClientProvider));
});

/// The matter of each task on Dziś, by routine (A23). The day view does not
/// carry it, but its tasks are the routine rows of the day's agenda
/// (personal-agent's `/today` reads `GET /agenda` for the day), and those
/// carry their matter (ADR-API-126 there). So Dziś reads the day's agenda
/// too, whenever it reads the day, and keeps the rows that have a matter.
/// Empty when it cannot be read: the rows then show no matter.
final todayMattersProvider =
    FutureProvider.autoDispose<Map<String, AgendaRoutineItem>>((ref) async {
  // Both watched before the first await: a watch after it is not
  // reliably tracked (A24 D7, from the stack review).
  final repo = ref.watch(todayAgendaRepositoryProvider);
  final view = await ref.watch(todayProvider.future);
  if (view.day.isEmpty) return const {};
  try {
    final agenda = await repo.fetchAgenda(view.day);
    return {
      for (final r in agenda.routineItems)
        if (r.matterId != null) r.routineId: r,
    };
  } on Object {
    return const {};
  }
});
