import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/openings_port.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/features/openings/data/api_openings.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// The log of what the owner opened, in personal-agent (its ADR-CORE-154).
/// The app binds `openingsLogProvider` over it in `main`.
final deskOpeningsPortProvider = Provider<OpeningsPort>((ref) {
  return ApiOpenings(ref.watch(apiClientProvider), client: 'desk');
});

/// "Ostatnio otwierane", read again after each opening told.
final recentlyOpenedProvider = FutureProvider.autoDispose<List<OpenedRow>>((
  ref,
) {
  ref.watch(openingsChangesProvider);
  return ref.watch(deskOpeningsPortProvider).recent();
});
