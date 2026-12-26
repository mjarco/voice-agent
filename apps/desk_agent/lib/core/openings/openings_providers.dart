import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/openings_port.dart';
import 'package:pa_core/features/openings/data/api_openings.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// The log of what the owner opened, in personal-agent (its ADR-CORE-154).
/// The app binds `openingsLogProvider` over it in `main`.
final deskOpeningsPortProvider = Provider<OpeningsPort>((ref) {
  return ApiOpenings(ref.watch(apiClientProvider), client: 'desk');
});
