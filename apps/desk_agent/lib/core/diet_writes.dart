import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/data/api_diet_repository.dart';
import 'package:pa_core/features/diet/domain/diet_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// The diet's reads and writes, in `core` so a card outside Jedzenie (under a
/// reply, A13 D6) can write too. A write made in the desk is sent as
/// `source: phone`, `pa_core`'s value: personal-agent knows no `desk` source,
/// and adding one changes its API (A13 D2, as A10 D2 and A12 D2).
final dietRepositoryProvider = Provider<DietRepository>((ref) {
  return ApiDietRepository(ref.watch(apiClientProvider));
});

/// Counts the diet's changes made outside Jedzenie: a meal the agent logged
/// in a reply, a card's Popraw or Cofnij. Jedzenie's reads and Dziś watch it
/// and read again (the phone's `dietChangedProvider`).
final dietWritesProvider = StateProvider<int>((_) => 0);
