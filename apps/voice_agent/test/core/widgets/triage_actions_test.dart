import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:pa_core/testing/fake_progress.dart';
import 'package:voice_agent/core/widgets/triage_actions.dart';

class _Port implements TriagePort {
  final letGoCalls = <(String, String)>[];

  @override
  Future<void> letGo(String id, String text) async =>
      letGoCalls.add((id, text));

  final movedCalls = <(String, String)>[];

  @override
  Future<void> moved(String id, String text) async => movedCalls.add((id, text));

  _Port(this.open_);
  final List<Triage> open_;
  ({String id, TriageReason reason, String text, DateTime until})? postponed;

  @override
  Future<List<Triage>> open() async => open_;

  @override
  Future<Triage> talk(String id) async => open_.single;

  @override
  Future<void> postpone(String id,
      {required TriageReason reason, required String text, required DateTime until}) async {
    postponed = (id: id, reason: reason, text: text, until: until);
  }
}

const _t = Triage(
  id: 't1',
  subjectKind: 'matter',
  subjectId: 'm1',
  title: 'Wymienić kran',
  matterId: 'm1',
  routineId: 'r1',
  day: '2026-12-22',
  slot: '12:30',
  picked: 'quiet_matter',
  stuckSince: '2026-11-27',
  open: true,
);

Widget _app(_Port port, Widget child, {FakeProgress? progress}) => ProviderScope(
      overrides: [
        triagePortProvider.overrideWithValue(port),
        progressPortProvider.overrideWithValue(progress ?? FakeProgress()),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  for (final (button, send) in [
    ('triage-moved', 'what-moved-save'),
    ('triage-postpone', 'triage-postpone-send'),
  ]) {
    testWidgets('$button opens over the tab bar, not under it', (tester) async {
      await tester.pumpWidget(_app(
        _Port([_t]),
        Stack(
          children: [
            Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) =>
                    const Scaffold(body: TriageBar(matterId: 'm1')),
              ),
            ),
            const Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: 80,
                width: double.infinity,
                child: ColoredBox(color: Colors.black),
              ),
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(button)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key(send)));
      await tester.pumpAndSettle();
      expect(find.byKey(Key(send)).hitTestable(), findsOneWidget);
    });
  }

  testWidgets('an older personal-agent has no "To się ruszyło"', (tester) async {
    await tester.pumpWidget(_app(
      _Port([_t]),
      const TriageBar(matterId: 'm1'),
      progress: FakeProgress()..error = ProgressException('x', unsupported: true),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('triage-moved')), findsNothing);
    expect(find.byKey(const Key('triage-postpone')), findsOneWidget);
  });

  testWidgets('To się ruszyło answers with a sentence', (tester) async {
    final port = _Port([_t]);
    await tester.pumpWidget(_app(port, const TriageBar(matterId: 'm1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('triage-moved')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('what-moved-text')), 'kupiłem kran');
    await tester.pump();
    await tester.tap(find.byKey(const Key('what-moved-save')));
    await tester.pumpAndSettle();
    expect(port.movedCalls, [('t1', 'kupiłem kran')]);
    expect(find.text('Zapisane, triaż zamknięty'), findsOneWidget);
  });

  testWidgets('an idea asks its question and may be let go', (tester) async {
    final port = _Port([
      Triage.fromMap(const {
        'id': 't1',
        'subject_kind': 'matter',
        'subject_id': 'm1',
        'matter_id': 'm1',
        'title': 'Obraz na ścianę',
        'open': true,
        'question': 'Nadal cię to ciągnie?',
        'can_let_go': true,
      }),
    ]);
    await tester.pumpWidget(_app(port, const TriageBar(matterId: 'm1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nadal cię to ciągnie?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('triage-let-go')));
    await tester.pumpAndSettle();
    expect(port.letGoCalls, isEmpty, reason: 'asked first');
    expect(find.textContaining('Możesz ją potem otworzyć'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('let-go-text')), ' już nie ');
    await tester.tap(find.byKey(const Key('let-go-send')));
    await tester.pumpAndSettle();
    expect(port.letGoCalls, [('t1', 'już nie')]);
    expect(find.text('Odpuszczone: Obraz na ścianę'), findsOneWidget);
  });

  testWidgets('a task let go is said to go for good', (tester) async {
    final port = _Port([
      Triage.fromMap(const {
        'id': 't1',
        'subject_kind': 'task',
        'subject_id': 'r1',
        'matter_id': 'm1',
        'title': 'Karmnik',
        'open': true,
        'can_let_go': true,
      }),
    ]);
    await tester.pumpWidget(_app(port, const TriageBar(matterId: 'm1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('triage-let-go')));
    await tester.pumpAndSettle();
    expect(find.text('Trafi do archiwum na stałe.'), findsOneWidget);
  });

  testWidgets('Przełóż waits for a reason and a day, then puts it off', (tester) async {
    final port = _Port([_t]);
    await tester.pumpWidget(_app(port, const TriageBar(matterId: 'm1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Triaż · nic się nie dzieje od'), findsOneWidget);

    await tester.tap(find.byKey(const Key('triage-postpone')));
    await tester.pumpAndSettle();
    final send = find.byKey(const Key('triage-postpone-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.tap(find.byKey(const Key('triage-reason-no_time')));
    await tester.pump();
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(find.byKey(const Key('triage-until-7')));
    await tester.enterText(find.byKey(const Key('triage-postpone-text')), 'święta');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    final today = DateTime.now();
    expect(port.postponed?.id, 't1');
    expect(port.postponed?.reason, TriageReason.noTime);
    expect(port.postponed?.text, 'święta');
    expect(port.postponed?.until, DateTime(today.year, today.month, today.day + 7));
    expect(find.textContaining('Przełożone na'), findsOneWidget);
  });

  test('the days after today are calendar days, also over the clock change', () {
    // 2026-10-25 has 25 hours in Warsaw, 2026-03-29 has 23.
    expect(calendarDaysAfter(DateTime(2026, 10, 25), 1), DateTime(2026, 10, 26));
    expect(calendarDaysAfter(DateTime(2026, 10, 23), 3), DateTime(2026, 10, 26));
    expect(calendarDaysAfter(DateTime(2026, 3, 28), 1), DateTime(2026, 3, 29));
    expect(calendarDaysAfter(DateTime(2026, 12, 28), 7), DateTime(2027, 1, 4));
  });

  testWidgets('no bar on a matter without an open triage', (tester) async {
    await tester.pumpWidget(_app(_Port([_t]), const TriageBar(matterId: 'm2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('triage-bar')), findsNothing);
  });

  testWidgets('the thread\'s bar has no Porozmawiaj', (tester) async {
    await tester.pumpWidget(_app(_Port([_t]), const TriageBar(matterId: 'm1', talk: false)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('triage-talk')), findsNothing);
    expect(find.byKey(const Key('triage-postpone')), findsOneWidget);
  });
}
