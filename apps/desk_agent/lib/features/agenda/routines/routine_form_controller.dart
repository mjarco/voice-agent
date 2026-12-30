import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routine_form_state.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/features/agenda/routines/routines_providers.dart';

/// The routine form's save: a create, or an edit sending only what changed
/// ([RoutinePatch.between]); a `409 overdue_occurrence` asks to tick off or
/// skip the owed day, then saves the same edit again. The phone's
/// `RoutineFormNotifier`, with the desk's Polish messages (A10).
class RoutineFormController extends StateNotifier<RoutineFormState> {
  RoutineFormController(
    this._repository, {
    DateTime Function() clock = DateTime.now,
  }) : _clock = clock,
       super(const RoutineFormState());

  final RoutinesRepository _repository;
  final DateTime Function() _clock;

  RoutineInput? _pendingInput;

  /// The routine edited and what changes in it; null for a new one.
  ({String id, RoutinePatch patch})? _pendingEdit;
  RoutineOverdueException? _overdue;

  RoutineFormState get current => state;

  /// Creates [input], or, with [old], sends what it changes in that routine;
  /// with nothing to send [old] itself counts as saved.
  Future<void> save(RoutineInput input, {Routine? old}) async {
    if (state.saving) return;
    _pendingInput = input;
    _pendingEdit = null;
    if (old != null) {
      final patch = RoutinePatch.between(old, input, today: _today());
      if (patch.isEmpty) {
        state = RoutineFormState(saved: old);
        return;
      }
      _pendingEdit = (id: old.id, patch: patch);
    }
    await _submit();
  }

  /// Resolves the owed day as [status], then saves the same edit again. A day
  /// resolved elsewhere meanwhile is no longer owed: saved all the same.
  Future<void> resolveOverdue(OccurrenceStatus status) async {
    final owed = _overdue;
    if (owed == null || state.saving) return;
    state = state.copyWith(saving: true, error: () => null);
    try {
      await _repository.resolve(
        owed.routineId,
        status,
        scheduledFor: owed.scheduledFor,
      );
    } on RoutineAlreadyResolvedException {
      // Resolved elsewhere: saved again below.
    } on RoutinesException catch (e) {
      if (!mounted) return;
      // Not asked again by itself: the next save asks.
      state = state.copyWith(
        saving: false,
        error: () => e.message,
        overdueDay: () => null,
      );
      return;
    }
    if (!mounted) return;
    state = state.copyWith(saving: false);
    await _submit();
  }

  void dismissOverdue() {
    _overdue = null;
    state = state.copyWith(overdueDay: () => null);
  }

  void clearErrorField() {
    if (state.errorField == null) return;
    state = state.copyWith(errorField: () => null);
  }

  String _today() {
    final now = _clock();
    return formatRoutineDay(DateTime(now.year, now.month, now.day));
  }

  Future<void> _submit() async {
    final input = _pendingInput;
    if (input == null) return;
    _overdue = null;
    state = const RoutineFormState(saving: true);
    try {
      final edit = _pendingEdit;
      final saved = edit == null
          ? await _repository.createRoutine(input)
          : await _repository.editRoutine(edit.id, edit.patch);
      if (!mounted) return;
      if (saved.existing) {
        state = state.copyWith(
          saving: false,
          error: () =>
              '„${saved.name}” już jest na liście: nic nie '
              'zapisano. Wybierz inną nazwę.',
          errorField: () => RoutineFormField.name,
        );
        return;
      }
      state = state.copyWith(saving: false, saved: saved);
    } on RoutineOverdueException catch (e) {
      if (!mounted) return;
      _overdue = e;
      state = state.copyWith(saving: false, overdueDay: () => e.scheduledFor);
    } on RoutineNameTakenException catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        saving: false,
        error: () => e.message,
        errorField: () => RoutineFormField.name,
      );
    } on RoutineInvalidRRuleException catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        saving: false,
        error: () => e.message,
        errorField: () => input.lastDay != null
            ? RoutineFormField.lastDay
            : RoutineFormField.schedule,
      );
    } on RoutinesException catch (e) {
      if (!mounted) return;
      state = state.copyWith(saving: false, error: () => e.message);
    }
  }
}

/// One controller per form or page: keyed by the edited routine's id, null
/// for a new one.
final routineFormControllerProvider = StateNotifierProvider.autoDispose
    .family<RoutineFormController, RoutineFormState, String?>((ref, _) {
      return RoutineFormController(
        ref.watch(routinesRepositoryProvider),
        clock: ref.watch(routinesClockProvider),
      );
    });
