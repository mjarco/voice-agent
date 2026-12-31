import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/data/api_routines_repository.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/api_client_provider.dart';

/// Routines live under Agenda, as on the phone (ADR-ARCH-012): the list, a
/// routine's page and the form are pages pushed from Agenda's header (A10).
///
/// A routine made here is sent with pa_core's `source: phone`: personal-agent
/// accepts only web / phone / chat / migration, and a `desk` source would be
/// a change of its API contract (A10 D2).
final routinesRepositoryProvider = Provider<RoutinesRepository>((ref) {
  return ApiRoutinesRepository(ref.watch(apiClientProvider));
});

/// Every routine, archived and ended ones too.
final routinesProvider = FutureProvider.autoDispose<List<Routine>>((ref) {
  ref.watch(progressChangesProvider);
  watchAreas(ref, [PaArea.commitments]);
  return ref.watch(routinesRepositoryProvider).fetchRoutines();
});

/// One routine with its ticks, newest first.
final routineDetailProvider = FutureProvider.autoDispose
    .family<
      ({
        Routine routine,
        List<RoutineOccurrence> ticks,
        List<Postponement> moves,
      }),
      String
    >((
      ref,
      id,
    ) async {
      ref.watch(progressChangesProvider);
      watchAreas(ref, [PaArea.commitments]);
      final repo = ref.watch(routinesRepositoryProvider);
      final results = await Future.wait([
        repo.fetchRoutineDetail(id),
        repo.fetchOccurrences(id),
        repo.fetchPostponements(id),
      ]);
      return (
        routine: results[0] as Routine,
        ticks: results[1] as List<RoutineOccurrence>,
        moves: results[2] as List<Postponement>,
      );
    });

/// Today's source; tests replace it.
final routinesClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);
