import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';

/// The longest sentence personal-agent keeps.
const progressMaxLength = 1000;

/// Port for progress in personal-agent (ADR-CORE-152 there): the owner says
/// in a sentence what moved, and reads what moved lately.
///
/// Dziś, the agenda, a commitment and a matter all use it, and features do
/// not import each other (ADR-ARCH-003), so the port lives in `core/`. The
/// adapter is `ApiProgress` in `features/progress/data/`. Every call throws
/// [ProgressException].
abstract class ProgressPort {
  /// Keeps [text] on the commitment [routineId]. The entry kept, or null when
  /// it was a triage's own commitment: the sentence answered the triage.
  Future<ProgressEntry?> sayOnCommitment(String routineId, String text);

  /// Keeps [text] as a note of the matter [matterId]; the note's id.
  Future<String> sayOnMatter(String matterId, String text);

  Future<void> undoOnCommitment(String routineId, String entryId);
  Future<void> undoOnMatter(String matterId, String entryId);

  /// What was said and saved on a commitment, newest first.
  Future<List<ProgressEntry>> history(String routineId);

  /// What moved in the last [days] days, newest first.
  Future<List<MovedRow>> moved({int days = 7});
}

class ProgressException implements Exception {
  ProgressException(this.message, {this.unsupported = false});

  /// PA's own words when it refused.
  final String message;

  /// This personal-agent is older and has no such route.
  final bool unsupported;

  @override
  String toString() => message;
}

/// Default-throws provider (ADR-ARCH-004): bound on the root `ProviderScope`.
final progressPortProvider = Provider<ProgressPort>((ref) {
  throw UnimplementedError(
    'progressPortProvider must be overridden in the app composition root',
  );
});
