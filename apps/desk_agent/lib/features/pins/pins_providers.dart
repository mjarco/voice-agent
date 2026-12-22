import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/data/api_pins_repository.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final pinsRepositoryProvider = Provider<PinsRepository>((ref) {
  return ApiPinsRepository(ref.watch(apiClientProvider));
});

/// The owner's pins (named facts the agent keeps), read from personal-agent
/// (`GET /pins`). Read-only in this slice (A3 D11); opening a pin's text and
/// unpinning come later. Refetched on refresh and whenever the client changes.
final pinsProvider = FutureProvider.autoDispose<List<PinSummary>>((ref) {
  return ref.watch(pinsRepositoryProvider).fetchPins();
});
