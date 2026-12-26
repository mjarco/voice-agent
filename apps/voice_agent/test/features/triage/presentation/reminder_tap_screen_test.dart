import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:voice_agent/core/widgets/triage_actions.dart';
import 'package:voice_agent/features/triage/presentation/reminder_tap_screen.dart';

Triage triageOf({String matterId = 'm1'}) => Triage(
      id: 't1',
      subjectKind: matterId.isEmpty ? 'task' : 'matter',
      subjectId: matterId.isEmpty ? 'r9' : 'm1',
      title: 'Wymienić kran',
      matterId: matterId,
      routineId: 'r1',
      day: '2026-12-22',
      slot: '12:30',
      picked: 'quiet_matter',
      stuckSince: '2026-11-27',
      open: true,
    );

class FakeTriagePort implements TriagePort {
  final letGoCalls = <(String, String)>[];

  @override
  Future<void> letGo(String id, String text) async =>
      letGoCalls.add((id, text));

  final movedCalls = <(String, String)>[];

  @override
  Future<void> moved(String id, String text) async => movedCalls.add((id, text));

  FakeTriagePort(this.triages, {this.fail = false, this.talkFails = false, this.talkHangs = false});
  final List<Triage> triages;
  final bool fail;
  final bool talkFails;
  final bool talkHangs;
  final talked = <String>[];

  @override
  Future<List<Triage>> open() async {
    if (fail) throw TriageException('offline');
    return triages;
  }

  @override
  Future<Triage> talk(String id) async {
    talked.add(id);
    if (talkFails) throw TriageException('offline');
    if (talkHangs) return Completer<Triage>().future;
    final t = triages.firstWhere((t) => t.id == id);
    return Triage(
      id: t.id, subjectKind: t.subjectKind, subjectId: t.subjectId, title: t.title,
      matterId: 'm-new', routineId: t.routineId, day: t.day, slot: t.slot,
      picked: t.picked, stuckSince: t.stuckSince, open: true,
    );
  }

  @override
  Future<void> postpone(String id,
      {required TriageReason reason, required String text, required DateTime until}) async {}
}

/// Where the tap lands, and whether Back leads anywhere from there.
bool canGoBack = false;

Future<String> landing(WidgetTester tester, TriagePort port,
    {String routine = 'r1', Duration? after}) async {
  String? at;
  Object? extra;
  final router = GoRouter(
    initialLocation: '/reminder/$routine',
    routes: [
      GoRoute(
        path: '/reminder/:routineId',
        builder: (_, s) => ReminderTapScreen(routineId: s.pathParameters['routineId']!),
      ),
      GoRoute(path: '/today', builder: (_, s) => const Text('today')),
      GoRoute(path: '/agenda', builder: (_, s) {
        at = '/agenda';
        return const Text('agenda');
      }),
      GoRoute(path: '/conversation/:id', builder: (_, s) {
        at = s.uri.toString();
        extra = s.extra;
        return const Text('thread');
      }),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [triagePortProvider.overrideWithValue(port)],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  if (after != null) {
    await tester.pump(after);
    await tester.pumpAndSettle();
  }
  canGoBack = router.canPop();
  return '$at${extra == null ? '' : ' $extra'}';
}

void main() {
  testWidgets('a triage\'s reminder opens its talk with the first line', (tester) async {
    final got = await landing(tester, FakeTriagePort([triageOf()]));
    expect(got, '/conversation/new?matter=m1 $triageStarter');
    expect(canGoBack, isTrue, reason: 'the thread opens over Dziś');
  });

  testWidgets('a loose task\'s triage gets its matter first', (tester) async {
    final port = FakeTriagePort([triageOf(matterId: '')]);
    final got = await landing(tester, port);
    expect(port.talked, ['t1']);
    expect(got, '/conversation/new?matter=m-new $triageStarter');
  });

  testWidgets('any other reminder opens the agenda', (tester) async {
    expect(await landing(tester, FakeTriagePort([triageOf()]), routine: 'r2'), '/agenda');
  });

  testWidgets('the agenda when PA cannot name the loose task\'s matter', (tester) async {
    final port = FakeTriagePort([triageOf(matterId: '')], talkFails: true);
    expect(await landing(tester, port), '/agenda');
  });

  testWidgets('the agenda when PA does not name the matter in time', (tester) async {
    final port = FakeTriagePort([triageOf(matterId: '')], talkHangs: true);
    expect(await landing(tester, port, after: const Duration(seconds: 6)), '/agenda');
  });

  testWidgets('offline, the agenda at once', (tester) async {
    expect(await landing(tester, FakeTriagePort([], fail: true)), '/agenda');
  });
}
