import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:pa_core/features/routines/data/routines_commitment_port.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';
import 'package:voice_agent/core/widgets/not_done.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeRoutinesRepository repo,
  RoutineKind kind, {
  String? day = '2027-01-01',
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        commitmentPortProvider.overrideWithValue(RoutinesCommitmentPort(repo)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => askNotDone(
                context,
                id: 'r1',
                name: 'Kupić farbę',
                kind: kind,
                day: day,
                clock: () => DateTime(2027, 1, 1, 9),
              ),
              child: const Text('ask'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('ask'));
  await tester.pumpAndSettle();
}

void main() {
  late FakeRoutinesRepository repo;
  setUp(() => repo = FakeRoutinesRepository());

  testWidgets('a one-off goes to another day with its reason, and back', (
    tester,
  ) async {
    await _pump(tester, repo, RoutineKind.oneOff);
    expect(find.text('Nie dziś'), findsOneWidget);
    await tester.tap(find.byKey(const Key('not-done-reason-no_time')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('not-done-in-3')));
    await tester.pumpAndSettle();

    expect(repo.calls, ['postpone r1 2027-01-04 (no_time)']);
    expect(find.text('Przełożone na 04.01: Kupić farbę'), findsOneWidget);

    await tester.tap(find.text('Cofnij'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'undo postpone r1');
  });

  testWidgets('a one-off already ahead offers only later days', (tester) async {
    await _pump(tester, repo, RoutineKind.oneOff, day: '2027-01-04');
    expect(find.text('Przełóż'), findsOneWidget);
    expect(find.byKey(const Key('not-done-in-1')), findsNothing);
    expect(find.byKey(const Key('not-done-in-3')), findsNothing);
    expect(find.byKey(const Key('not-done-in-7')), findsOneWidget);
  });

  testWidgets('a repeating one drops its day only', (tester) async {
    await _pump(tester, repo, RoutineKind.recurring);
    expect(find.byKey(const Key('not-done-pick')), findsNothing);
    await tester.tap(find.byKey(const Key('not-done-skip')));
    await tester.pumpAndSettle();
    expect(repo.calls, ['resolve r1 2027-01-01 skipped']);
    await tester.tap(find.text('Cofnij'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'unresolve r1 2027-01-01');
  });

  testWidgets('a someday one is let go in the owner\'s words', (tester) async {
    await _pump(tester, repo, RoutineKind.someday, day: null);
    await tester.tap(find.byKey(const Key('not-done-reason-other')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('not-done-text')), 'mam już');
    await tester.tap(find.byKey(const Key('not-done-skip')));
    await tester.pumpAndSettle();
    expect(repo.calls, ['resolve r1 null skipped (other mam już)']);
  });

  testWidgets('the answer is stored when the row left under the sheet', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          commitmentPortProvider.overrideWithValue(
            RoutinesCommitmentPort(repo),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, on, _) => !on
                  ? const SizedBox()
                  : Builder(
                      builder: (context) => TextButton(
                        onPressed: () => askNotDone(
                          context,
                          id: 'r1',
                          name: 'Kupić farbę',
                          kind: RoutineKind.oneOff,
                          day: '2027-01-01',
                          clock: () => DateTime(2027, 1, 1, 9),
                        ),
                        child: const Text('ask'),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    // A live refresh reads the list again.
    shown.value = false;
    await tester.pump();
    await tester.tap(find.byKey(const Key('not-done-in-1')));
    await tester.pumpAndSettle();
    expect(repo.calls, ['postpone r1 2027-01-02']);
    expect(find.text('Przełożone na 02.01: Kupić farbę'), findsOneWidget);
  });

  testWidgets('closing the sheet changes nothing', (tester) async {
    await _pump(tester, repo, RoutineKind.oneOff);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);
  });

  testWidgets('a refusal is said', (tester) async {
    repo.actionError = RoutineAlreadyResolvedException('x');
    await _pump(tester, repo, RoutineKind.oneOff);
    await tester.tap(find.byKey(const Key('not-done-in-1')));
    await tester.pumpAndSettle();
    expect(find.text('Już odhaczone'), findsOneWidget);
    expect(find.text('Cofnij'), findsNothing);
  });
}
