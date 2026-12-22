import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/pin_writer.dart';
import 'package:pa_core/features/pins/data/api_pin_writer.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// Pins written from the desk: a new pin and an edit (Pinezki), a chat
/// message pinned (Rozmowy). In core so both sections reach it without
/// importing each other (A14 D1). Tests override it with a fake.
final deskPinWriterProvider = Provider<PinWriter>((ref) {
  return ApiPinWriter(ref.watch(apiClientProvider));
});
