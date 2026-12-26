import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/openings_port.dart';
import 'package:pa_core/core/openings/openings_log.dart';

/// The log this app writes; null (a test, an app without one) writes nothing.
final openingsLogProvider = Provider<OpeningsLog?>((ref) => null);

/// The log an app binds [openingsLogProvider] to: what waited on the device
/// goes out at the start and whenever the app comes back to the front. The
/// app's root watches the provider, so this does not wait for the first page.
OpeningsLog startOpeningsLog(Ref ref, OpeningsPort port) {
  final changes = ref.read(openingsChangesProvider.notifier);
  final log = OpeningsLog(port, onSent: () => changes.state++);
  final front = AppLifecycleListener(onResume: () => unawaited(log.flush()));
  ref.onDispose(front.dispose);
  unawaited(log.flush());
  return log;
}

/// Counts the sendings PA took, so "Ostatnio otwierane" reads itself again.
final openingsChangesProvider = StateProvider<int>((ref) => 0);

/// The thing counted last, so that one stay is one opening: a page covered by
/// another and shown again counts again only when the other one counted too.
final _countedProvider = Provider<_Counted>((ref) => _Counted());

class _Counted {
  String? key;
}

/// Tells [openingsLogProvider] that the page [child] shows a thing, once it
/// has been in view for [OpeningsLog.moment]. Draws nothing of its own.
///
/// In view is what the owner can see: not under another page or on a hidden
/// tab (both stop the tickers), and not while the app is in the background.
class OpeningWatch extends ConsumerStatefulWidget {
  const OpeningWatch({
    super.key,
    required this.kind,
    required this.id,
    required this.child,
  });

  final OpenedKind kind;

  /// Null while the page has nothing to count yet (a conversation not
  /// started).
  final String? id;
  final Widget child;

  @override
  ConsumerState<OpeningWatch> createState() => _OpeningWatchState();
}

class _OpeningWatchState extends ConsumerState<OpeningWatch> {
  Timer? _clock;
  late final _Counted _counted = ref.read(_countedProvider);
  int _seconds = 0;
  bool _shown = false;

  /// The key this page put in [_counted], if it did.
  String? _mine;

  String get _key => '${widget.kind.name} ${widget.id}';

  @override
  void initState() {
    super.initState();
    _counted; // read while the ref is alive, for dispose
    if (ref.read(openingsLogProvider) != null) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    }
  }

  @override
  void didUpdateWidget(OpeningWatch old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind || old.id != widget.id) {
      _seconds = 0;
      _forget();
    }
  }

  /// The stay this page counted is over; one another page counted is not.
  void _forget() {
    if (_mine != null && _counted.key == _mine) _counted.key = null;
    _mine = null;
  }

  @override
  void dispose() {
    _clock?.cancel();
    _forget();
    super.dispose();
  }

  void _tick() {
    final state = WidgetsBinding.instance.lifecycleState;
    final awake =
        state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (!_shown || !awake || widget.id == null) {
      // Short looks do not add up.
      _seconds = 0;
      return;
    }
    if (_counted.key == _key) return;
    if (++_seconds < OpeningsLog.moment.inSeconds) return;
    _seconds = 0;
    _counted.key = _mine = _key;
    unawaited(ref.read(openingsLogProvider)?.opened(widget.kind, widget.id!));
  }

  @override
  Widget build(BuildContext context) {
    _shown = TickerMode.valuesOf(context).enabled;
    return widget.child;
  }
}
