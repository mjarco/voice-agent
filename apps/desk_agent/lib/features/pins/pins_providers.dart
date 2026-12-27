import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/data/api_pin_line_ticker.dart';
import 'package:pa_core/features/pins/data/api_pins_repository.dart';
import 'package:pa_core/features/pins/domain/pin_draft_store.dart';
import 'package:pa_core/features/pins/domain/pin_lines.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/api_client_provider.dart';

final pinsRepositoryProvider = Provider<PinsRepository>((ref) {
  return ApiPinsRepository(ref.watch(apiClientProvider));
});

/// The owner's pins (named texts the agent keeps), read from personal-agent
/// (`GET /pins`), newest first. Refetched on refresh, after a write, and
/// whenever the client changes.
final pinsProvider = FutureProvider.autoDispose<List<PinSummary>>((ref) {
  watchAreas(ref, [PaArea.pins]);
  return ref.watch(pinsRepositoryProvider).fetchPins();
});

/// One pin with its text (`GET /pins/{id}`).
final pinDetailProvider = FutureProvider.autoDispose.family<PinDetail, String>((
  ref,
  recordId,
) {
  watchAreas(ref, [PaArea.pins]);
  return ref.watch(pinsRepositoryProvider).fetchPin(recordId);
});

/// What the right side of Pinezki shows (A14 D1).
sealed class PinPane {
  const PinPane();
}

/// Nothing picked yet.
class PinPaneEmpty extends PinPane {
  const PinPaneEmpty();
}

/// The pin [recordId], read.
class PinPaneView extends PinPane {
  const PinPaneView(this.recordId);
  final String recordId;
}

/// The form: a new pin when [pin] is null, else an edit of it.
class PinPaneForm extends PinPane {
  const PinPaneForm([this.pin]);
  final PinDetail? pin;
}

final pinPaneProvider = StateProvider<PinPane>((ref) => const PinPaneEmpty());

/// Unsaved forms, kept while the app runs: switching to another pin or
/// another section keeps what was typed (A14 D1). The key is the edited pin's
/// id, or '' for a new pin. Not kept across a restart of the app.
final pinDraftsProvider = StateProvider<Map<String, PinDraft>>(
  (ref) => const {},
);

/// Ticks a pin's task item in personal-agent, by its line (A14 D2).
final pinLineTickerProvider = Provider<PinLineTicker>((ref) {
  return ApiPinLineTicker(ref.watch(apiClientProvider));
});
