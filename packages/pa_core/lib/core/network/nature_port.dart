import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';

/// What a kind is said of.
enum NatureSubject {
  commitment('routines'),
  matter('matters');

  const NatureSubject(this.path);

  /// Its route in personal-agent.
  final String path;
}

/// The longest answer personal-agent keeps.
const natureAnswerMaxLength = 500;

/// Port for the kind and the importance of commitments and matters
/// (ADR-CORE-153 of personal-agent). In `core/` as every section shows them
/// (ADR-ARCH-003); the adapter is `ApiNature` in `features/nature/data/`.
/// Every call throws [NatureException].
abstract class NaturePort {
  /// Keeps the owner's word. What is null stays as it is; an empty string
  /// takes a word back and PA guesses again.
  Future<Nature?> say(
    NatureSubject subject,
    String id, {
    String? kind,
    String? importance,
    Map<String, String>? details,
  });

  /// The kinds and importances to choose from.
  Future<NatureWords> words();
}

class NatureException implements Exception {
  NatureException(this.message, {this.unsupported = false});

  /// PA's own words when it refused.
  final String message;

  /// This personal-agent is older and knows no kinds.
  final bool unsupported;

  @override
  String toString() => message;
}

/// Default-throws provider (ADR-ARCH-004): bound on the root `ProviderScope`.
final naturePortProvider = Provider<NaturePort>((ref) {
  throw UnimplementedError(
    'naturePortProvider must be overridden in the app composition root',
  );
});
