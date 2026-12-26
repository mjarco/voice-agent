import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/openings_port.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/openings/openings_log.dart';
import 'package:pa_core/testing/fake_openings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the queue', () {
    test('an opening goes at once, dated when it was opened', () async {
      final pa = FakeOpenings();
      final log = OpeningsLog(pa, clock: () => DateTime(2026, 12, 26, 10));
      await log.opened(OpenedKind.matter, 'm1');
      final o = pa.batches.single.single;
      expect(o.openedAt.toLocal(), DateTime(2026, 12, 26, 9, 59, 55));
      expect(o.id, hasLength(32));
      await log.flush();
      expect(pa.batches, hasLength(1), reason: 'sent once');
    });

    test('what cannot go stays, over a restart too, with the same id', () async {
      final pa = FakeOpenings()..answer = OpeningsSent.later;
      await OpeningsLog(pa).opened(OpenedKind.file, 'docs/a.md');
      final id = pa.batches.single.single.id;
      pa.answer = OpeningsSent.settled;
      await OpeningsLog(pa).flush();
      expect(pa.batches.last.single.id, id);
      await OpeningsLog(pa).flush();
      expect(pa.batches, hasLength(2));
    });

    test('two at once are both kept, and a long queue goes in parts', () async {
      final pa = FakeOpenings()..answer = OpeningsSent.later;
      final log = OpeningsLog(pa);
      await Future.wait([
        for (var i = 0; i < 250; i++) log.opened(OpenedKind.matter, 'm$i'),
      ]);
      pa
        ..answer = OpeningsSent.settled
        ..batches.clear();
      await log.flush();
      expect(pa.batches.map((b) => b.length), [200, 50]);
      expect(pa.sent.toSet(), hasLength(250));
    });

    test('a broken copy on the device is an empty queue', () async {
      SharedPreferences.setMockInitialValues({'openings_queue_v1': '{'});
      final pa = FakeOpenings();
      await OpeningsLog(pa).opened(OpenedKind.matter, 'm1');
      expect(pa.sent, ['matter m1']);
    });
  });

  group('the watch', () {
    late FakeOpenings pa;
    final nav = GlobalKey<NavigatorState>();

    Widget page(OpenedKind kind, String? id) =>
        OpeningWatch(kind: kind, id: id, child: const SizedBox());

    Future<void> pump(WidgetTester t, Widget home) => t.pumpWidget(
      ProviderScope(
        overrides: [
          openingsLogProvider.overrideWith((ref) => OpeningsLog(pa)),
        ],
        child: MaterialApp(navigatorKey: nav, home: home),
      ),
    );

    Future<void> stay(WidgetTester t, int seconds) async {
      for (var i = 0; i < seconds; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      await t.pump();
    }

    setUp(() => pa = FakeOpenings());

    testWidgets('five seconds in view are one opening, however long', (t) async {
      await pump(t, page(OpenedKind.matter, 'm1'));
      await stay(t, 4);
      expect(pa.sent, isEmpty);
      await stay(t, 30);
      expect(pa.sent, ['matter m1']);
    });

    testWidgets('a page under another does not count, and back from one that '
        'counted it counts again', (t) async {
      await pump(t, page(OpenedKind.matter, 'm1'));
      await stay(t, 6);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => page(OpenedKind.commitment, 'r1'),
        ),
      );
      await t.pumpAndSettle();
      await stay(t, 6);
      nav.currentState!.pop();
      await t.pumpAndSettle();
      await stay(t, 6);
      expect(pa.sent, ['matter m1', 'commitment r1', 'matter m1']);
    });

    testWidgets('a look in between does not start a new stay', (t) async {
      await pump(t, page(OpenedKind.matter, 'm1'));
      await stay(t, 6);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => page(OpenedKind.commitment, 'r1'),
        ),
      );
      await stay(t, 2);
      nav.currentState!.pop();
      await stay(t, 8);
      expect(pa.sent, ['matter m1']);
    });

    testWidgets('nothing counts in the background or before there is an id', (
      t,
    ) async {
      await pump(t, page(OpenedKind.conversation, null));
      await stay(t, 8);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await pump(t, page(OpenedKind.conversation, 'c1'));
      await stay(t, 8);
      expect(pa.sent, isEmpty);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await stay(t, 6);
      expect(pa.sent, ['conversation c1']);
    });

    testWidgets('short looks do not add up', (t) async {
      await pump(t, page(OpenedKind.matter, 'm1'));
      await stay(t, 3);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await stay(t, 3);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await stay(t, 3);
      expect(pa.sent, isEmpty);
      await stay(t, 3);
      expect(pa.sent, ['matter m1']);
    });

    testWidgets('the same thing twice on the stack is one stay', (t) async {
      await pump(t, page(OpenedKind.matter, 'm1'));
      await stay(t, 6);
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => page(OpenedKind.matter, 'm1')),
      );
      await t.pumpAndSettle();
      await stay(t, 6);
      nav.currentState!.pop();
      await t.pumpAndSettle();
      await stay(t, 8);
      expect(pa.sent, ['matter m1']);
    });

    testWidgets('a page that changed its thing and closed holds back neither', (
      t,
    ) async {
      await pump(t, page(OpenedKind.file, 'a.md'));
      await stay(t, 6);
      await pump(t, page(OpenedKind.file, 'b.md'));
      await stay(t, 2);
      await pump(t, const SizedBox());
      await pump(t, page(OpenedKind.file, 'a.md'));
      await stay(t, 6);
      expect(pa.sent, ['file a.md', 'file a.md']);
    });

    testWidgets('the root alone sends what waited, and tells the list', (
      t,
    ) async {
      pa.answer = OpeningsSent.later;
      await OpeningsLog(pa).opened(OpenedKind.matter, 'm1');
      pa
        ..answer = OpeningsSent.settled
        ..batches.clear();
      final c = ProviderContainer(
        overrides: [
          openingsLogProvider.overrideWith((ref) => startOpeningsLog(ref, pa)),
        ],
      );
      addTearDown(c.dispose);
      c.read(openingsLogProvider);
      await t.pump();
      expect(pa.sent, ['matter m1']);
      expect(c.read(openingsChangesProvider), 1);
    });
  });
}
