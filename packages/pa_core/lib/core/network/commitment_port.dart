import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/not_done.dart';

/// Port for what Dziś, the agenda, a matter and a commitment's page all do to
/// a commitment of personal-agent: not today (its ADR-CORE-165) and a step
/// ticked (ADR-CORE-163).
///
/// Features do not import each other (ADR-ARCH-003), so the port lives in
/// `core/`. The adapter is `RoutinesCommitmentPort` in `features/routines/data/`,
/// bound in the app's composition root (ADR-ARCH-006). Every method throws
/// [CommitmentException].
abstract class CommitmentPort {
  /// Drops the [day] of a recurring one, or ends any other undone.
  Future<void> skip(String id, {String? day, NotDoneWhy why});

  /// Takes a [skip] back.
  Future<void> unskip(String id, {String? day});

  /// Moves an open one-off to the later day [to] (`YYYY-MM-DD`).
  Future<void> postpone(String id, String to, {NotDoneWhy why});

  /// Takes the last [postpone] back.
  Future<void> undoPostpone(String id);

  /// Ticks a step, or with [done] false takes its tick back; of a recurring
  /// one for its occurrence of [day].
  Future<void> tickStep(
    String id,
    String stepId, {
    required bool done,
    String? day,
  });
}

class CommitmentException implements Exception {
  const CommitmentException(this.message);

  /// Said to the owner as it is.
  final String message;

  @override
  String toString() => message;
}

/// Default-throws provider (ADR-ARCH-004): bound on the root `ProviderScope`.
final commitmentPortProvider = Provider<CommitmentPort>((ref) {
  throw UnimplementedError(
    'commitmentPortProvider must be overridden in the app composition root',
  );
});
