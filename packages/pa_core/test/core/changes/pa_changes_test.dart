import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/sse_client.dart';

/// An SseClient whose every GET is the next scripted connection.
class _ScriptedSse extends SseClient {
  _ScriptedSse(this.connections) : super(apiClient: ApiClient());

  final List<StreamController<SseEvent>> connections;
  int opened = 0;

  @override
  Stream<SseEvent> get(String path) {
    final c = connections[opened];
    opened++;
    return c.stream;
  }
}

void main() {
  group('PaChange.fromEvent', () {
    test('reads hello and change', () {
      final h = PaChange.fromEvent(
        const SseEvent(event: 'hello', data: '{"seq":4,"areas":["matters"]}'),
      )!;
      expect(h.hello, isTrue);
      expect(h.everything, isTrue);
      expect(h.touches('files'), isTrue);

      final c = PaChange.fromEvent(
        const SseEvent(
          event: 'change',
          data: '{"seq":5,"areas":["files","matters"]}',
        ),
      )!;
      expect(c.seq, 5);
      expect(c.touches('files'), isTrue);
      expect(c.touches('shopping'), isFalse);
      expect(c.everything, isFalse);
    });

    test('all means everything; unknown events and bad data are dropped', () {
      final all = PaChange.fromEvent(
        const SseEvent(event: 'change', data: '{"seq":6,"areas":["all"]}'),
      )!;
      expect(all.touches('pins'), isTrue);
      expect(
        PaChange.fromEvent(const SseEvent(event: 'other', data: '{}')),
        isNull,
      );
      expect(
        PaChange.fromEvent(const SseEvent(event: 'change', data: 'nope')),
        isNull,
      );
    });
  });

  group('PaChangesListener', () {
    test('passes notices on and connects again after a drop', () async {
      final first = StreamController<SseEvent>();
      final second = StreamController<SseEvent>();
      final sse = _ScriptedSse([first, second]);
      final listener = PaChangesListener(sse: sse, delay: (_) => Duration.zero);
      final got = <PaChange>[];
      final sub = listener.changes.listen(got.add);
      listener.start();

      first.add(const SseEvent(event: 'hello', data: '{"seq":1}'));
      first.add(
        const SseEvent(event: 'change', data: '{"seq":2,"areas":["files"]}'),
      );
      await pumpEventQueue();
      expect(got.map((c) => c.seq), [1, 2]);

      first.addError(Exception('drop'));
      await first.close();
      await pumpEventQueue();
      expect(sse.opened, 2);

      second.add(const SseEvent(event: 'hello', data: '{"seq":2}'));
      await pumpEventQueue();
      expect(got.last.hello, isTrue);

      await listener.stop();
      await sub.cancel();
      await second.close();
      expect(listener.running, isFalse);
    });

    test('a start right after a stop runs one loop, not two', () async {
      final conns = List.generate(4, (_) => StreamController<SseEvent>());
      final sse = _ScriptedSse(conns);
      final listener = PaChangesListener(sse: sse, delay: (_) => Duration.zero);
      listener.start();
      await pumpEventQueue();
      expect(sse.opened, 1);
      unawaited(listener.stop());
      listener.start();
      await pumpEventQueue();
      // The second start's connection only: the first loop left.
      expect(sse.opened, 2);
      await conns[1].close();
      await pumpEventQueue();
      expect(sse.opened, 3);
      await listener.dispose();
      // Not awaited: a connection nobody listened to never reports done.
      for (final c in conns) {
        unawaited(c.close());
      }
    });

    test('waits longer after each failure, at most 30 s', () {
      expect(PaChangesListener.defaultDelay(1), const Duration(seconds: 1));
      expect(PaChangesListener.defaultDelay(3), const Duration(seconds: 4));
      expect(PaChangesListener.defaultDelay(9), const Duration(seconds: 30));
    });
  });
}
