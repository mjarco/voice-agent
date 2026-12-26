import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/features/nature/data/api_nature.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// Kinds and importance in personal-agent (its ADR-CORE-153). In core because
/// Dziś, Agenda and Sprawy all use them, and features do not import each
/// other.
final deskNaturePortProvider = Provider<NaturePort>((ref) {
  return ApiNature(ref.watch(apiClientProvider));
});

/// The kinds to choose from; null when they cannot be read or personal-agent
/// is older, so nothing offers a choice.
final natureWordsProvider = FutureProvider.autoDispose<NatureWords?>((
  ref,
) async {
  try {
    return await ref.watch(deskNaturePortProvider).words();
  } on NatureException {
    return null;
  }
});
