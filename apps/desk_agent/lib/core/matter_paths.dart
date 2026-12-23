import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/matters/data/api_matters_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// The path of each mini matter (A27; personal-agent's ADR-CORE-141): its id
/// to the titles from the top-level matter down to it, "Prezenty", "Prezent
/// dla mamy". Agenda's and Dziś's rows carry only their matter's id and
/// title, so the matter beside a commitment reads its path from here. In
/// core, as both sections show it and features do not import each other.
/// A top-level matter is not listed (its title is its path); empty when the
/// matters cannot be read, or from an older server, so a row shows its
/// matter's title as before.
final matterPathsProvider =
    FutureProvider.autoDispose<Map<String, List<String>>>((ref) async {
      try {
        final all = await ApiMattersRepository(
          ref.watch(apiClientProvider),
        ).fetchMatters();
        return {
          for (final m in all)
            if (m.path.isNotEmpty) m.id: m.titlePath,
        };
      } on Object {
        return const {};
      }
    });
