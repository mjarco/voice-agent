import 'dart:async';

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
  NatureException(
    this.message, {
    this.unsupported = false,
    this.unreachable = false,
  });

  /// PA's own words when it refused.
  final String message;

  /// This personal-agent is older and knows no kinds.
  final bool unsupported;

  /// PA did not answer: the same may work later. A missing address or a
  /// refused token waits for its correction, which makes a new client.
  final bool unreachable;

  @override
  String toString() => message;
}

/// The words of [port], for each app's own autoDispose provider: null on an
/// older personal-agent, and while PA cannot be reached, when [ref] asks
/// again every [every] until it can. One failure at the start must not take
/// the choice away until a restart.
Future<NatureWords?> readNatureWords(
  Ref ref,
  NaturePort port, {
  Duration every = const Duration(seconds: 30),
}) async {
  var gone = false;
  Timer? again;
  ref.onDispose(() {
    gone = true;
    again?.cancel();
  });
  try {
    return await port.words();
  } on NatureException catch (e) {
    if (e.unreachable && !gone) again = Timer(every, ref.invalidateSelf);
    return null;
  }
}

/// Default-throws provider (ADR-ARCH-004): bound on the root `ProviderScope`.
final naturePortProvider = Provider<NaturePort>((ref) {
  throw UnimplementedError(
    'naturePortProvider must be overridden in the app composition root',
  );
});
