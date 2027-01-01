import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

/// [CommitmentPort] over the routines' repository.
class RoutinesCommitmentPort implements CommitmentPort {
  RoutinesCommitmentPort(this._repository);

  final RoutinesRepository _repository;

  @override
  Future<void> skip(
    String id, {
    String? day,
    NotDoneWhy why = NotDoneWhy.none,
  }) => _said(
    () => _repository.resolve(
      id,
      OccurrenceStatus.skipped,
      scheduledFor: day,
      why: why,
    ),
  );

  @override
  Future<void> unskip(String id, {String? day}) =>
      _said(() => _repository.unresolve(id, scheduledFor: day));

  @override
  Future<void> postpone(
    String id,
    String to, {
    NotDoneWhy why = NotDoneWhy.none,
  }) => _said(() => _repository.postpone(id, to, why: why));

  @override
  Future<void> undoPostpone(String id) =>
      _said(() => _repository.undoPostpone(id));

  @override
  Future<void> tickStep(
    String id,
    String stepId, {
    required bool done,
    String? day,
  }) => _said(
    () => _repository.tickStep(id, stepId, done: done, scheduledFor: day),
  );

  static Future<void> _said(Future<void> Function() call) async {
    try {
      await call();
    } on RoutineAlreadyResolvedException {
      throw const CommitmentException('Już odhaczone');
    } on RoutineNotActiveException {
      throw const CommitmentException('Zadanie jest wstrzymane');
    } on RoutinesException catch (e) {
      throw CommitmentException('Nie zapisano: ${e.message}');
    }
  }
}
