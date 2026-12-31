import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation_summary.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/chat/data/api_conversation_summaries.dart';
import 'package:pa_core/features/chat/domain/conversation_summaries.dart';
import 'package:pa_core/features/matters/data/api_matters_repository.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';
import 'package:pa_core/features/pins/data/api_pins_repository.dart';
import 'package:pa_core/features/routines/data/api_routines_repository.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/features/matters/matter_words.dart';

final mattersRepositoryProvider = Provider<MattersRepository>((ref) {
  return ApiMattersRepository(ref.watch(apiClientProvider));
});

/// The matters list: the review's proposals awaiting the owner's yes or no,
/// then every other matter in the server's order (A11). Refetched on refresh,
/// after each write and whenever the client changes.
final mattersProvider =
    FutureProvider.autoDispose<
      ({List<MatterSummary> proposed, List<MatterSummary> matters})
    >((ref) async {
      ref.watch(progressChangesProvider);
      watchAreas(ref, [PaArea.matters, PaArea.commitments]);
      final repo = ref.watch(mattersRepositoryProvider);
      final results = await Future.wait([
        repo.fetchMatters(filter: MatterFilter.proposed),
        repo.fetchMatters(),
      ]);
      return (proposed: results[0], matters: results[1]);
    });

/// One matter with its timeline and links.
final matterDetailProvider = FutureProvider.autoDispose
    .family<MatterDetail, String>((ref, id) {
      ref.watch(progressChangesProvider);
      watchAreas(ref, [PaArea.matters, PaArea.commitments, PaArea.conversations]);
      return ref.watch(mattersRepositoryProvider).fetchMatter(id);
    });

/// The active tasks and routines of a matter, the ended ones too: a done task
/// says so and can be taken back (Z15). What is read again after a write.
final matterRoutinesProvider = FutureProvider.autoDispose
    .family<List<Routine>, String>((ref, id) {
      ref.watch(progressChangesProvider);
      watchAreas(ref, [PaArea.matters, PaArea.commitments]);
      return ref.watch(mattersRepositoryProvider).fetchTasks(id);
    });

/// A matter's agenda (personal-agent's ADR-API-126): its open tasks, overdue
/// first, someday last.
final matterTasksProvider = FutureProvider.autoDispose
    .family<List<MatterTask>, String>((ref, id) async {
      final routines = await ref.watch(matterRoutinesProvider(id).future);
      final today = ref.watch(mattersClockProvider)();
      return [
        for (final r in routines)
          if (!r.ended && r.status == RoutineStatus.active)
            MatterTask.of(r, today),
      ]..sort(MatterTask.compare);
    });

/// What can be joined to a matter (A11 D2): the routines and tasks that are
/// not archived or ended, and the pins. Read through pa_core's repositories,
/// as a feature does not import another one.
final linkCandidatesProvider =
    FutureProvider.autoDispose<
      ({List<Routine> routines, List<PinSummary> pins})
    >((ref) async {
      watchAreas(ref, [PaArea.commitments, PaArea.pins]);
      final client = ref.watch(apiClientProvider);
      final results = await Future.wait([
        ApiRoutinesRepository(client).fetchRoutines(),
        ApiPinsRepository(client).fetchPins(),
      ]);
      final routines = [
        for (final r in results[0] as List<Routine>)
          if (r.status != RoutineStatus.archived && !r.ended) r,
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final pins = [...results[1] as List<PinSummary>]
        ..sort(
          (a, b) => a.pinName.toLowerCase().compareTo(b.pinName.toLowerCase()),
        );
      return (routines: routines, pins: pins);
    });

/// The summaries personal-agent writes of a joined conversation (its
/// ADR-CORE-140).
final conversationSummariesProvider = Provider<ConversationSummaries>((ref) {
  return ApiConversationSummaries(ref.watch(apiClientProvider));
});

/// A joined conversation, or the part of it a matter joined: a link's span.
typedef SummarySpan = ({
  String conversationId,
  String? fromEventId,
  String? toEventId,
});

SummarySpan spanOf(MatterLink l) => (
  conversationId: l.targetId,
  fromEventId: l.fromEventId,
  toEventId: l.toEventId,
);

/// The summary of a span, written by PA when it keeps none or a stale one
/// (3 to 6 s the first time). Asked only while a row of the history is open
/// and its link carries no current summary (A22 D11). Dropped when the row
/// closes; PA keeps what it wrote, so the next ask is instant.
final conversationSummaryProvider = FutureProvider.autoDispose
    .family<ConversationSummary, SummarySpan>((ref, span) {
      return ref
          .watch(conversationSummariesProvider)
          .summary(
            span.conversationId,
            fromEventId: span.fromEventId,
            toEventId: span.toEventId,
          );
    });

/// Today's source for a matter's agenda and history days; tests pin it.
final mattersClockProvider = Provider<DateTime Function()>((_) => DateTime.now);
