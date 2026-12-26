import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/triage.dart';

/// Port for the triages of personal-agent (ADR-CORE-138 there).
///
/// Dziś, the agenda, Sprawa and the thread all show a triage, and features do
/// not import each other (ADR-ARCH-003), so the port lives in `core/`. The
/// adapter is `ApiTriages` in `features/triage/data/`, bound in
/// `app_main.dart` (ADR-ARCH-006).
abstract class TriagePort {
  /// The open triages. Throws [TriageException].
  Future<List<Triage>> open();

  /// The matter the talk is held in: a loose task gets one here. Throws
  /// [TriageException].
  Future<Triage> talk(String id);

  /// Puts a triage off until [until]; [text] may be empty. Throws
  /// [TriageException], with PA's message when it refused.
  Future<void> postpone(
    String id, {
    required TriageReason reason,
    required String text,
    required DateTime until,
  });

  /// "To się ruszyło": what the owner did already, in [text]. It is kept as
  /// progress of the triage's subject, and the triage closes. Throws
  /// [TriageException].
  Future<void> moved(String id, String text);

  /// "Odpuszczam": the subject is let go for good, a task archived, a matter
  /// closed; [text] says why and may be empty. Throws [TriageException].
  Future<void> letGo(String id, String text);
}

class TriageException implements Exception {
  TriageException(this.message, {this.closed = false, this.unsupported = false});
  final String message;

  /// PA answered that the triage is closed already.
  final bool closed;

  /// This personal-agent is older and has no such answer.
  final bool unsupported;

  @override
  String toString() => message;
}

/// Default-throws provider (ADR-ARCH-004): bound on the root `ProviderScope`.
final triagePortProvider = Provider<TriagePort>((ref) {
  throw UnimplementedError(
    'triagePortProvider must be overridden in the app composition root',
  );
});
