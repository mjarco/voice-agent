import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:pa_core/features/triage/data/api_triages.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/api_client_provider.dart';

/// personal-agent's triages (`/triages`). In core because Dziś and Agenda both
/// show a triage on the row of its commitment, and features do not import
/// each other (A9).
final deskTriagePortProvider = Provider<TriagePort>((ref) {
  return ApiTriages(ref.watch(apiClientProvider));
});

/// The open triages by the id of their commitment; empty when PA cannot be
/// read, so a row simply shows no triage.
final openTriagesProvider =
    FutureProvider.autoDispose<TriagesByRoutine>((ref) async {
  // A sentence may have answered a triage.
  ref.watch(progressChangesProvider);
  watchAreas(ref, [PaArea.matters, PaArea.commitments]);
  try {
    final list = await ref.watch(deskTriagePortProvider).open();
    return {for (final t in list) if (t.routineId.isNotEmpty) t.routineId: t};
  } on Object {
    return const {};
  }
});
