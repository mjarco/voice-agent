import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/features/progress/data/api_progress.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// Progress in personal-agent (its ADR-CORE-152). In core because Dziś, a
/// commitment and a matter all use it, and features do not import each other.
final deskProgressPortProvider = Provider<ProgressPort>((ref) {
  return ApiProgress(ref.watch(apiClientProvider));
});

/// What was said and saved on a commitment, newest first; null when it
/// cannot be read or personal-agent is older, so the page shows no field.
final commitmentProgressProvider = FutureProvider.autoDispose
    .family<List<ProgressEntry>?, String>((ref, routineId) async {
      try {
        return await ref.watch(deskProgressPortProvider).history(routineId);
      } on ProgressException {
        return null;
      }
    });
