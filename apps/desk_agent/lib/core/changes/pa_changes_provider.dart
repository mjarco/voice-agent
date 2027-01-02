import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:pa_core/core/network/sse_client.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// The areas personal-agent names in its change stream (its ADR-API-161).
/// A read names the ones it shows with [watchAreas].
abstract final class PaArea {
  static const matters = 'matters';
  static const commitments = 'commitments';
  static const conversations = 'conversations';
  static const files = 'files';
  static const shopping = 'shopping';
  static const pins = 'pins';
  static const places = 'places';
  static const diet = 'diet';
  static const finance = 'finance';
  static const calendar = 'calendar';
  static const health = 'health';
  static const today = 'today';
  static const openings = 'openings';
  static const mentions = 'mentions';
}

/// A counter per area, raised by every notice naming it. `*` is raised when
/// everything is to be read again (a new connection after a drop, notices
/// missed).
class AreaTicks extends StateNotifier<Map<String, int>> {
  AreaTicks() : super(const {});

  static const _everything = '*';

  bool _firstHello = true;

  /// Raises the counters of [change]'s areas. The first hello is not
  /// counted: every read is fresh at the start anyway.
  void take(PaChange change) {
    if (change.hello && _firstHello) {
      _firstHello = false;
      return;
    }
    final next = Map<String, int>.of(state);
    if (change.everything) {
      next[_everything] = (next[_everything] ?? 0) + 1;
    } else {
      for (final a in change.areas) {
        next[a] = (next[a] ?? 0) + 1;
      }
    }
    state = next;
  }

  /// The sum of [areas]' counters and the everything counter: it moves when
  /// any of them does.
  static int sumOf(Map<String, int> ticks, Iterable<String> areas) {
    var n = ticks[_everything] ?? 0;
    for (final a in areas) {
      n += ticks[a] ?? 0;
    }
    return n;
  }
}

final areaTicksProvider = StateNotifierProvider<AreaTicks, Map<String, int>>(
  (ref) => AreaTicks(),
);

/// Makes the read [ref] belongs to read again when personal-agent says one
/// of [areas] changed, whoever changed it: the agent in a chat, the phone, a
/// job in the background.
void watchAreas(Ref ref, List<String> areas) {
  ref.watch(areaTicksProvider.select((t) => AreaTicks.sumOf(t, areas)));
}

/// Listens to personal-agent's change stream while the window lives; a new
/// address or token starts a new listener. Watched by the root window.
/// Not started while no address is set.
final paChangesListenerProvider = Provider<PaChangesListener>((ref) {
  final client = ref.watch(apiClientProvider);
  final listener = PaChangesListener(sse: SseClient(apiClient: client));
  final configured = (client.baseUrl ?? '').isNotEmpty;
  if (!configured) return listener;
  final ticks = ref.read(areaTicksProvider.notifier);
  final sub = listener.changes.listen(ticks.take);
  listener.start();
  ref.onDispose(() {
    sub.cancel();
    listener.dispose();
  });
  return listener;
});
