import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';

/// One task of a matter's agenda as the screen shows it (04 §4 of the
/// discussion): when it is due in words, whether it is overdue, and the day a
/// tick is for.
class MatterTask {
  const MatterTask({
    required this.routine,
    required this.when,
    required this.overdue,
    required this.canTick,
    this.scheduledFor,
  });

  final Routine routine;

  /// "pon 17.11", "od 10.11", "kiedyś", "co pon · 17.11".
  final String when;
  final bool overdue;

  /// How that reads for its kind: an idea is never late.
  Lateness get late =>
      Lateness.ofNature(overdue: overdue, nature: routine.nature);

  /// A swipe can tick it off: a one-off or someday task, or a recurring one
  /// due today or before.
  final bool canTick;

  /// The day a recurring routine's tick is for; null for the others.
  final String? scheduledFor;

  String get id => routine.id;

  static const _weekdays = ['pon', 'wt', 'śr', 'czw', 'pt', 'sob', 'niedz'];

  static String _short(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

  static MatterTask of(Routine r, DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    final next = r.nextDue == null ? null : DateTime.tryParse(r.nextDue!);
    if (r.isRecurring) {
      final due = next != null && !next.isAfter(day);
      return MatterTask(
        routine: r,
        when: next == null ? 'cyklicznie' : 'cyklicznie · ${_weekdays[next.weekday - 1]} ${_short(next)}',
        overdue: next != null && next.isBefore(day),
        canTick: due,
        scheduledFor: due ? r.nextDue : null,
      );
    }
    if (next == null) {
      return MatterTask(routine: r, when: 'kiedyś', overdue: false, canTick: true);
    }
    if (next.isBefore(day)) {
      return MatterTask(routine: r, when: 'od ${_short(next)}', overdue: true, canTick: true);
    }
    final when = next == day
        ? 'dziś'
        : next == day.add(const Duration(days: 1))
            ? 'jutro'
            : '${_weekdays[next.weekday - 1]} ${_short(next)}';
    return MatterTask(routine: r, when: when, overdue: false, canTick: true);
  }

  /// Overdue first, then by day, someday last.
  static int compare(MatterTask a, MatterTask b) {
    if (a.late.isLate != b.late.isLate) return a.late.isLate ? -1 : 1;
    final da = a.routine.nextDue, db = b.routine.nextDue;
    if (da == null && db == null) return a.routine.name.compareTo(b.routine.name);
    if (da == null) return 1;
    if (db == null) return -1;
    return da.compareTo(db);
  }
}

sealed class MatterTasksState {
  const MatterTasksState();
}

class MatterTasksLoading extends MatterTasksState {
  const MatterTasksLoading();
}

class MatterTasksLoaded extends MatterTasksState {
  const MatterTasksLoaded(this.tasks);
  final List<MatterTask> tasks;
}

class MatterTasksError extends MatterTasksState {
  const MatterTasksError(this.message);
  final String message;
}

/// A matter's agenda: its open tasks, added, ticked off and removed from the
/// matter's screen (the owner's M6: "zobaczyć moją agendę powiązaną z daną
/// sprawą i móc dodać nowe zadanie lub usunąć stare"). Each write returns
/// true on success and reads the agenda again; on failure it records
/// [lastActionError].
class MatterTasksNotifier extends StateNotifier<MatterTasksState> {
  MatterTasksNotifier(this._repository, this._matterId, {DateTime Function()? now})
      : _now = now ?? DateTime.now,
        super(const MatterTasksLoading()) {
    load();
  }

  final MattersRepository _repository;
  final String _matterId;
  final DateTime Function() _now;
  String? lastActionError;

  /// Tasks taken off the screen whose write has not been asked for yet (a
  /// removal waits for its undo to run out); a read in between keeps them off.
  final Set<String> _hidden = {};

  Future<void> load() async {
    try {
      final routines = await _repository.fetchTasks(_matterId);
      final today = _now();
      final tasks = [
        for (final r in routines)
          if (!r.ended && r.status == RoutineStatus.active && !_hidden.contains(r.id))
            MatterTask.of(r, today),
      ]..sort(MatterTask.compare);
      if (mounted) state = MatterTasksLoaded(tasks);
    } catch (e) {
      if (mounted && state is! MatterTasksLoaded) state = MatterTasksError(e.toString());
    }
  }

  /// Takes a task off the screen at once (a swipe), before its write returns.
  void hide(String id) {
    _hidden.add(id);
    final s = state;
    if (s is MatterTasksLoaded) {
      state = MatterTasksLoaded([for (final t in s.tasks) if (t.id != id) t]);
    }
  }

  Future<bool> add(String name, {String? dueOn}) =>
      _write(() => _repository.addTask(_matterId, name, dueOn: dueOn));

  /// Puts back a task taken off with [hide] whose write was not asked for.
  Future<void> unhide(String id) {
    _hidden.remove(id);
    return load();
  }

  /// A recurring routine comes back with its next day once ticked.
  Future<bool> done(MatterTask t) {
    _hidden.remove(t.id);
    return _write(() => _repository.resolveTask(t.id, scheduledFor: t.scheduledFor));
  }

  Future<bool> undoDone(MatterTask t) =>
      _write(() => _repository.unresolveTask(t.id, scheduledFor: t.scheduledFor));

  /// Archives it; the screen asks only when the undo has run out, as
  /// personal-agent never takes an archived routine back.
  Future<bool> remove(MatterTask t) async {
    final ok = await _write(() => _repository.archiveTask(t.id));
    _hidden.remove(t.id);
    if (!ok && mounted) await load();
    return ok;
  }

  Future<bool> _write(Future<Object?> Function() call) async {
    lastActionError = null;
    try {
      await call();
      if (mounted) await load();
      return true;
    } catch (e) {
      lastActionError = e is MattersException ? e.message : e.toString();
      if (mounted) await load();
      return false;
    }
  }
}
