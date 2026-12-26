import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/routine.dart';

sealed class MattersException implements Exception {
  String get message;

  @override
  String toString() => message;
}

class MattersGeneralException extends MattersException {
  MattersGeneralException(this.message);
  @override
  final String message;
}

/// The matter (or its entry or link) does not exist (backend 404).
class MatterNotFoundException extends MattersException {
  MatterNotFoundException([this.message = 'Nie ma takiej sprawy']);
  @override
  final String message;
}

/// The server refused a write (`title_taken`, `not_proposed`, `link_taken`,
/// `invalid_request`). [message] is the server's own, meant to be shown as it
/// is.
class MatterRefusedException extends MattersException {
  MatterRefusedException(this.code, this.message);

  final String code;
  @override
  final String message;
}

/// What `GET /matters?status=` asks for. [current] sends no status: every
/// matter but the proposed ones.
enum MatterFilter { current, open, closed, proposed, all }

abstract class MattersRepository {
  /// Ordered by the server: proposed, active, waiting, paused, closed, then
  /// newest activity first.
  Future<List<MatterSummary>> fetchMatters({
    MatterFilter filter = MatterFilter.current,
  });

  Future<MatterDetail> fetchMatter(String id);

  /// A new matter; with [parentId], a mini matter inside that one
  /// (personal-agent's ADR-CORE-141; a title is unique among one parent's
  /// matters).
  Future<MatterDetail> createMatter({
    required String title,
    String keywords = '',
    String nextStep = '',
    String? parentId,
  });

  /// Moves the matter under [parentId], or to the top with null
  /// (`POST /matters/{id}/move`, ADR-CORE-141). Refused with a
  /// [MatterRefusedException]: a cycle (`invalid_request`), a title taken
  /// among the new siblings (`title_taken`), an open matter under a closed
  /// one (`matter_closed`), a proposed matter (`proposed`).
  Future<MatterDetail> moveMatter(String id, {String? parentId});

  /// Changes only the fields given; an empty [nextStep], [waitingFor] or
  /// [stateLine] clears it. [standing] pins the matter on Dziś or takes it
  /// off (personal-agent's ADR-CORE-158).
  Future<MatterDetail> editMatter(
    String id, {
    String? title,
    String? keywords,
    MatterStatus? status,
    String? nextStep,
    String? waitingFor,
    bool? standing,
    String? stateLine,
  });

  Future<void> deleteMatter(String id);

  /// The owner's yes to a proposed matter, as [status] (active or closed).
  Future<MatterDetail> accept(String id, MatterStatus status);

  /// The owner's no to a proposed matter: it is deleted.
  Future<void> drop(String id);

  Future<MatterEntry> addEntry(String id, String text);

  Future<void> deleteEntry(String id, String entryId);

  Future<void> unlink(String id, String linkId);

  /// Joins a routine or a pin ([kind], by its id; a pin by its record id) to
  /// the matter. A thing joins one matter at most: one joined elsewhere is
  /// refused with `link_taken` (a [MatterRefusedException]).
  Future<MatterLink> link(String id, MatterLinkKind kind, String targetId);

  // The matter's agenda (personal-agent's ADR-API-126): its routines, read and
  // changed through the routines' routes.

  /// The matter's active routines, ended ones included (the caller drops
  /// them).
  Future<List<Routine>> fetchTasks(String matterId);

  /// A task joined to the matter: on [dueOn] (`YYYY-MM-DD`), or someday.
  Future<Routine> addTask(String matterId, String name, {String? dueOn});

  /// Done; a recurring routine needs the day, [scheduledFor].
  Future<void> resolveTask(String routineId, {String? scheduledFor});
  Future<void> unresolveTask(String routineId, {String? scheduledFor});

  /// Off the agenda: archived, which the history keeps (04 §4 of the
  /// discussion). personal-agent never takes an archived routine back, so
  /// the screen asks for this only when its undo has run out.
  Future<void> archiveTask(String routineId);
}
