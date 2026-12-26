import 'package:pa_core/core/models/opened.dart';

/// Port for the log of what the owner opened (ADR-CORE-154 of
/// personal-agent). The adapter is `ApiOpenings` in
/// `features/openings/data/`; the queue before it is `OpeningsLog`.
abstract class OpeningsPort {
  /// Sends [openings], at most [maxBatch]. What it gives says whether they
  /// may leave the device.
  Future<OpeningsSent> send(List<Opening> openings);

  /// "Ostatnio otwierane", the latest first; empty on an older
  /// personal-agent. Throws [OpeningsUnread] when it cannot be read now.
  Future<List<OpenedRow>> recent();

  static const maxBatch = 200;
}

class OpeningsUnread implements Exception {}

enum OpeningsSent {
  /// Kept, or refused for good: PA would never take them.
  settled,

  /// Not now: PA could not be reached, or did not let this app in.
  later,
}
