import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:voice_agent/core/providers/agent_turns_provider.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';
import 'package:voice_agent/core/providers/app_foreground_provider.dart';
import 'package:voice_agent/core/providers/commitment_changes.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/providers/shopping_list_changes_provider.dart';

/// The last gathered notice of personal-agent's change stream (ADR-API-161
/// there). A screen with no counter of its own listens to it and reads again
/// when the notice touches its area; see [listenToArea].
final paChangeProvider = StateProvider<PaChange?>((ref) => null);

/// Calls [read] when personal-agent says [area] changed, whoever changed it.
void listenToArea(WidgetRef ref, String area, void Function() read) {
  ref.listen<PaChange?>(paChangeProvider, (_, change) {
    if (change?.touches(area) ?? false) read();
  });
}

/// Reads a provider again when personal-agent says one of [areas] changed.
/// What it showed stays until the new answer comes.
void rereadOnChange(Ref ref, List<String> areas) {
  ref.listen<PaChange?>(paChangeProvider, (_, change) {
    if (change != null && areas.any(change.touches)) ref.invalidateSelf();
  });
}

/// How the bridge waits; a test shortens it.
class PaChangesTiming {
  const PaChangesTiming({
    this.gather = const Duration(milliseconds: 700),
    this.leave = const Duration(seconds: 15),
    this.fresh = const Duration(seconds: 5),
  });

  /// Notices within this become one read: a chat turn writes for a while.
  final Duration gather;

  /// The stream closes this long after the app leaves the screen, so a pulled
  /// notification shade does not read everything again.
  final Duration leave;

  /// A first hello within this of the start is not a change: every read is
  /// fresh. A later one means the server was out of reach, and is.
  final Duration fresh;
}

final paChangesTimingProvider = Provider<PaChangesTiming>(
  (ref) => const PaChangesTiming(),
);

/// Listens to personal-agent's change stream while the app is on screen and
/// tells the screens that are alive, through the counters they already read
/// themselves again on (ADR-ARCH-008) and [paChangeProvider]. Watched by the
/// app's root. In the background nothing listens: coming back opens a new
/// connection, whose hello reads everything again.
///
/// The area `today` (a written day story) is not passed on: reading the day
/// may itself have it written.
final paChangesBridgeProvider = Provider<void>((ref) {
  final sse = ref.watch(sseClientProvider);
  if ((sse.apiClient.baseUrl ?? '').isEmpty) return;
  final timing = ref.watch(paChangesTimingProvider);
  final listener = PaChangesListener(sse: sse);
  final started = DateTime.now();
  final areas = <String>{};
  var first = true;
  Timer? gather;
  Timer? leave;

  void tell() {
    final change = PaChange(seq: 0, areas: Set.of(areas));
    areas.clear();
    bool any(List<String> names) => names.any(change.touches);

    if (any(const ['commitments', 'calendar'])) {
      // Dziś, the agenda, a commitment, the matters.
      commitmentChanged(ref.container);
    } else if (any(const ['matters', 'places'])) {
      ref.read(progressChangesProvider.notifier).state++;
    }
    if (any(const ['diet', 'health'])) {
      // The diet's day and Dziś follow the answered turns.
      ref.read(agentTurnsProvider.notifier).state++;
    }
    if (any(const ['shopping'])) {
      ref.read(shoppingListChangesProvider.notifier).state++;
    }
    ref.read(paChangeProvider.notifier).state = change;
  }

  final sub = listener.changes.listen((c) {
    final skip =
        c.hello && first && DateTime.now().difference(started) < timing.fresh;
    first = false;
    if (skip) return;
    areas.addAll(c.everything ? const {PaChange.all} : c.areas);
    // Not pushed back by later ones: steady writes still show.
    gather ??= Timer(timing.gather, () {
      gather = null;
      tell();
    });
  });

  ref.listen<bool>(appForegroundedProvider, (_, foreground) {
    leave?.cancel();
    if (foreground) {
      listener.start();
    } else {
      leave = Timer(timing.leave, () => unawaited(listener.stop()));
    }
  }, fireImmediately: true);

  ref.onDispose(() {
    gather?.cancel();
    leave?.cancel();
    unawaited(sub.cancel());
    unawaited(listener.dispose());
  });
});
