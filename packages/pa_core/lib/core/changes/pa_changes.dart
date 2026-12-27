import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pa_core/core/network/sse_client.dart';

/// One notice of personal-agent's change stream (its ADR-API-161): the areas
/// that changed ("matters", "commitments", "files", …). A client reads again
/// what it shows of them; the notice carries no data.
@immutable
class PaChange {
  const PaChange({required this.seq, required this.areas, this.hello = false});

  /// `hello` opens every connection: notices before it are lost, so read
  /// everything shown again.
  const PaChange.hello(this.seq) : areas = const {}, hello = true;

  final int seq;
  final Set<String> areas;
  final bool hello;

  /// The area PA names when a client lagged behind.
  static const all = 'all';

  /// Read everything again: a new connection, or notices missed.
  bool get everything => hello || areas.contains(all);

  bool touches(String area) => everything || areas.contains(area);

  /// The notice of a stream's event; null for an event it does not know.
  static PaChange? fromEvent(SseEvent e) {
    if (e.event != 'hello' && e.event != 'change') return null;
    Map<String, dynamic> m;
    try {
      final decoded = jsonDecode(e.data);
      if (decoded is! Map<String, dynamic>) return null;
      m = decoded;
    } on FormatException {
      return null;
    }
    final seq = (m['seq'] as num?)?.toInt() ?? 0;
    if (e.event == 'hello') return PaChange.hello(seq);
    final areas = <String>{
      for (final a in (m['areas'] as List?) ?? const []) '$a',
    };
    return PaChange(seq: seq, areas: areas);
  }
}

/// Listens to `/changes` (under the client's `/api/v1` base) while started, and connects again after a
/// drop, waiting longer after each failure (1 s, 2 s, 4 s … at most 30 s).
/// Every connection begins with a hello, so a client that was away reads
/// again what it shows.
class PaChangesListener {
  PaChangesListener({
    required SseClient sse,
    Duration Function(int failures)? delay,
    this.path = '/changes',
  }) : _sse = sse,
       _delay = delay ?? defaultDelay;

  final SseClient _sse;
  final Duration Function(int failures) _delay;
  final String path;
  final _out = StreamController<PaChange>.broadcast();

  bool _running = false;
  // Which start a loop belongs to: a loop of an earlier start leaves even
  // when the listener runs again.
  int _generation = 0;
  StreamSubscription<SseEvent>? _sub;
  Completer<void>? _ended;
  Completer<void>? _wait;
  Timer? _timer;

  static Duration defaultDelay(int failures) =>
      Duration(seconds: failures >= 5 ? 30 : 1 << (failures - 1));

  /// The notices, hellos included.
  Stream<PaChange> get changes => _out.stream;

  bool get running => _running;

  void start() {
    if (_running) return;
    _running = true;
    unawaited(_run(++_generation));
  }

  Future<void> _run(int generation) async {
    bool current() => _running && generation == _generation;
    var failures = 0;
    while (current()) {
      final ended = _ended = Completer<void>();
      _sub = _sse
          .get(path)
          .listen(
            (e) {
              final c = PaChange.fromEvent(e);
              if (c == null) return;
              if (c.hello) failures = 0;
              if (!_out.isClosed) _out.add(c);
            },
            onError: (Object _) {},
            onDone: () {
              if (!ended.isCompleted) ended.complete();
            },
          );
      await ended.future;
      if (!current()) break;
      failures++;
      final wait = _wait = Completer<void>();
      _timer = Timer(_delay(failures), () {
        if (!wait.isCompleted) wait.complete();
      });
      await wait.future;
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Stops listening; [start] begins again.
  Future<void> stop() async {
    _running = false;
    _timer?.cancel();
    _timer = null;
    final w = _wait;
    if (w != null && !w.isCompleted) w.complete();
    // A cancelled subscription never calls onDone: end the loop's wait here,
    // so the loop leaves instead of staying parked (and a start right after
    // a stop does not run two loops).
    final e = _ended;
    if (e != null && !e.isCompleted) e.complete();
    await _sub?.cancel();
    _sub = null;
  }

  Future<void> dispose() async {
    await stop();
    await _out.close();
  }
}
