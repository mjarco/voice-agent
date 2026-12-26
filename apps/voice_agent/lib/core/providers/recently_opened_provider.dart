import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/openings_port.dart';
import 'package:pa_core/core/openings/opening_watch.dart';

/// The log of what the owner opened, in personal-agent; bound on the root
/// `ProviderScope`. Null without a binding: nothing is shown.
final openingsPortProvider = Provider<OpeningsPort?>((ref) => null);

/// "Ostatnio otwierane" on Dziś, read again after each opening told.
final recentlyOpenedProvider = FutureProvider.autoDispose<List<OpenedRow>>((
  ref,
) async {
  ref.watch(openingsChangesProvider);
  return await ref.watch(openingsPortProvider)?.recent() ?? const [];
});
