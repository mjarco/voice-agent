import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/network/nature_port.dart';

/// The kinds to choose from; null when they cannot be read or personal-agent
/// is older, so nothing offers a choice.
final natureWordsProvider = FutureProvider.autoDispose<NatureWords?>((
  ref,
) async {
  try {
    return await ref.watch(naturePortProvider).words();
  } on NatureException {
    return null;
  }
});
