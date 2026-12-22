import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/matters/data/api_matters_repository.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final mattersRepositoryProvider = Provider<MattersRepository>((ref) {
  return ApiMattersRepository(ref.watch(apiClientProvider));
});

/// The owner's current matters (everything but the proposed ones), read from
/// personal-agent (`GET /matters`), server-ordered. Read-only in this slice
/// (A3 D7). Refetched on refresh and whenever the client changes.
final mattersProvider = FutureProvider.autoDispose<List<MatterSummary>>((ref) {
  return ref.watch(mattersRepositoryProvider).fetchMatters();
});
