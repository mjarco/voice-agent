import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/features/progress/data/api_progress.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/api_client_provider.dart';

/// Progress in personal-agent (its ADR-CORE-152). In core because Dziś, a
/// commitment and a matter all use it, and features do not import each other.
final deskProgressPortProvider = Provider<ProgressPort>((ref) {
  return ApiProgress(ref.watch(apiClientProvider));
});

/// Counts the sentences "co się ruszyło" kept or taken back. Every read that
/// shows what moved watches it, so an undo from the message is seen also on
/// the screen gone back to.
final progressChangesProvider = StateProvider<int>((ref) => 0);

/// Whether personal-agent takes "To się ruszyło" on a triage: false only when
/// it is older and has no such route, so the button is not shown there.
final progressKnownProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    await ref.watch(deskProgressPortProvider).moved(days: 1);
    return true;
  } on ProgressException catch (e) {
    return !e.unsupported;
  }
});

/// What was said and saved on a commitment, newest first; null when it
/// cannot be read or personal-agent is older, so the page shows no field.
final commitmentProgressProvider = FutureProvider.autoDispose
    .family<List<ProgressEntry>?, String>((ref, routineId) async {
      ref.watch(progressChangesProvider);
      watchAreas(ref, [PaArea.commitments]);
      try {
        return await ref.watch(deskProgressPortProvider).history(routineId);
      } on ProgressException {
        return null;
      }
    });
