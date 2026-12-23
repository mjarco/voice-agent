import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routine_form_screen.dart';
import 'package:desk_agent/features/agenda/routines/routines_providers.dart';
import 'package:desk_agent/features/agenda/routines/routines_screen.dart';

import '../../../app/keys.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeRoutinesRepository repo,
  Widget home,
) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        routinesRepositoryProvider.overrideWithValue(repo),
        routinesClockProvider.overrideWithValue(
          () => DateTime(2026, 12, 22, 10),
        ),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('RoutinesScreen', () {
    testWidgets('groups active, paused and ended routines in Polish', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository()
        ..routines = [
          sampleRoutine(
            id: 'a',
            name: 'Leki',
            rrule: 'FREQ=WEEKLY;BYDAY=MO,WE',
            startTime: '08:00',
          ),
          sampleRoutine(id: 'p', name: 'Basen', status: RoutineStatus.paused),
          sampleRoutine(
            id: 'e',
            name: 'Stary kurs',
            ended: true,
            lastDay: '2026-12-01',
          ),
        ];
      await _pump(tester, repo, const RoutinesScreen());
      expect(find.text('Aktywne (1)'), findsOneWidget);
      expect(find.text('Wstrzymane (1)'), findsOneWidget);
      expect(find.text('Zakończone i w archiwum (1)'), findsOneWidget);
      expect(find.text('pn, śr · o 08:00'), findsOneWidget);
    });

    testWidgets('↓ Enter opens a routine, ⌘N the form (A29)', (tester) async {
      final repo = FakeRoutinesRepository()
        ..routines = [sampleRoutine(id: 'a', name: 'Leki')];
      await _pump(tester, repo, const DeskKeys(child: RoutinesScreen()));
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(RoutineDetailScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyN, meta: true);
      expect(find.byType(RoutineFormScreen), findsOneWidget);
    });

    testWidgets('a routine held by a closed matter has its own group, no '
        'pause or resume', (tester) async {
      final repo = FakeRoutinesRepository()
        ..routines = [
          sampleRoutine(id: 'a', name: 'Leki'),
          sampleRoutine(
            id: 'h',
            name: 'Kupić prezent',
            status: RoutineStatus.matterClosed,
          ),
        ];
      await _pump(tester, repo, const RoutinesScreen());
      expect(find.text('Wstrzymane, bo sprawa zamknięta (1)'), findsOneWidget);
      expect(find.text('Wstrzymane (1)'), findsNothing);
      expect(find.textContaining('sprawa zamknięta'), findsNWidgets(2));
      expect(find.byKey(const Key('routine-resume-h')), findsNothing);
      expect(find.byKey(const Key('routine-pause-h')), findsNothing);
    });

    testWidgets('pause and resume on a row call PA and read the list again', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository()
        ..routines = [
          sampleRoutine(id: 'a', name: 'Leki'),
          sampleRoutine(id: 'p', name: 'Basen', status: RoutineStatus.paused),
        ];
      await _pump(tester, repo, const RoutinesScreen());
      final before = repo.fetchCount;
      await tester.tap(find.byKey(const Key('routine-pause-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-resume-p')));
      await tester.pumpAndSettle();
      expect(repo.calls, containsAllInOrder(['pause a', 'activate p']));
      expect(repo.fetchCount, greaterThan(before));
    });
  });

  group('RoutineDetailScreen', () {
    testWidgets('end after a picked day sends last_day', (tester) async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(id: 'r1', name: 'Leki');
      await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
      await tester.tap(find.byKey(const Key('routine-end')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('edit r1'));
      expect(repo.lastPatch!.lastDay, (value: '2026-12-22'));
    });

    testWidgets('a held routine says its matter is closed and offers only '
        'the archive', (tester) async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(
          id: 'r1',
          name: 'Kupić prezent',
          status: RoutineStatus.matterClosed,
        );
      await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
      expect(find.textContaining('sprawa zamknięta'), findsOneWidget);
      expect(find.byKey(const Key('routine-resume')), findsNothing);
      expect(find.byKey(const Key('routine-pause')), findsNothing);
      expect(find.byKey(const Key('routine-done')), findsNothing);
      expect(find.byKey(const Key('routine-archive')), findsOneWidget);
    });

    testWidgets('Porozmawiaj opens a talk about the routine (A28 D6)', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(id: 'r1', name: 'Leki');
      await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
      await tester.tap(find.byKey(const Key('routine-talk')));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RoutineDetailScreen)),
      );
      final talk = container.read(pageRequestProvider)! as TalkPageRequest;
      expect(talk.text, 'O zadaniu „Leki”: ');
      expect(talk.matterId, isNull);
      expect(repo.calls, isNot(contains(startsWith('resolve'))));
    });

    testWidgets('archive asks first', (tester) async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(id: 'r1', name: 'Leki');
      await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
      await tester.tap(find.byKey(const Key('routine-archive')));
      await tester.pumpAndSettle();
      expect(repo.calls, isNot(contains('archive r1')));
      await tester.tap(find.byKey(const Key('routine-archive-confirm')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('archive r1'));
    });

    testWidgets('a one-off is ticked off here; a tick is undone with Cofnij', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(
          id: 'r1',
          name: 'Paszport',
          dueOn: '2026-12-30',
        )
        ..occurrences = [
          sampleOccurrence(routineId: 'r1', scheduledFor: '2026-12-20'),
        ];
      await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
      expect(find.byKey(const Key('routine-end')), findsNothing);
      await tester.tap(find.byKey(const Key('routine-done')));
      await tester.pumpAndSettle();
      expect(repo.calls, contains('resolve r1 null done'));
      await tester.tap(find.byKey(const Key('tick-undo-2026-12-20')));
      await tester.pumpAndSettle();
      // A one-off's only tick: no day sent.
      expect(repo.lastUnresolve, (routineId: 'r1', day: null));
    });
  });

  group('RoutineFormScreen', () {
    testWidgets('a name is required before anything is sent', (tester) async {
      final repo = FakeRoutinesRepository();
      await _pump(tester, repo, const RoutineFormScreen());
      await tester.tap(find.byKey(const Key('routine-save')));
      await tester.pumpAndSettle();
      expect(find.text('Podaj nazwę.'), findsOneWidget);
      expect(repo.calls, isEmpty);
    });

    testWidgets('chosen weekdays with steps create a weekly routine', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository();
      await _pump(tester, repo, const RoutineFormScreen());
      await tester.enterText(find.byKey(const Key('routine-name')), 'Siłownia');
      await tester.tap(find.byKey(const Key('routine-schedule')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wybrane dni tygodnia').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-day-TU')));
      await tester.tap(find.byKey(const Key('routine-day-TH')));
      await tester.enterText(find.byKey(const Key('routine-step-0')), 'Torba');
      await tester.pump();
      await tester.tap(find.byKey(const Key('routine-save')));
      await tester.pumpAndSettle();
      final input = repo.lastInput!;
      expect(input.name, 'Siłownia');
      expect((input.term as RecurringTerm).rrule, 'FREQ=WEEKLY;BYDAY=TU,TH');
      expect(input.steps, ['Torba']);
    });

    testWidgets('weekdays without a day is refused in the form', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository();
      await _pump(tester, repo, const RoutineFormScreen());
      await tester.enterText(find.byKey(const Key('routine-name')), 'X');
      await tester.tap(find.byKey(const Key('routine-schedule')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wybrane dni tygodnia').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-save')));
      await tester.pumpAndSettle();
      expect(
        find.text('Wybierz co najmniej jeden dzień tygodnia.'),
        findsOneWidget,
      );
      expect(repo.calls, isEmpty);
    });

    testWidgets('some day sends a someday term', (tester) async {
      final repo = FakeRoutinesRepository();
      await _pump(tester, repo, const RoutineFormScreen());
      await tester.enterText(find.byKey(const Key('routine-name')), 'Strych');
      await tester.tap(find.text('Kiedyś'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-save')));
      await tester.pumpAndSettle();
      expect(repo.lastInput!.term, isA<SomedayTerm>());
    });

    testWidgets('an edit fills the form and the owed-day dialog resolves it', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(
          id: 'r1',
          name: 'Rachunki',
          rrule: 'FREQ=MONTHLY;BYMONTHDAY=10',
          missed: RoutineMissed.waits,
        )
        ..saveAnswers.addAll([
          RoutineOverdueException(
            'open',
            routineId: 'r1',
            scheduledFor: '2026-12-10',
          ),
          sampleRoutine(id: 'r1', name: 'Rachunki'),
        ]);
      await _pump(tester, repo, const RoutineFormScreen(editId: 'r1'));
      expect(find.text('Rachunki'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('routine-monthday')), '15');
      await tester.tap(find.byKey(const Key('routine-save')));
      await tester.pumpAndSettle();
      expect(find.text('Zostało otwarte wystąpienie'), findsOneWidget);
      await tester.tap(find.byKey(const Key('overdue-done')));
      await tester.pumpAndSettle();
      expect(repo.calls, [
        'detail r1',
        'edit r1',
        'resolve r1 2026-12-10 done',
        'edit r1',
      ]);
      expect(
        (repo.lastPatch!.term as RecurringTerm).rrule,
        'FREQ=MONTHLY;BYMONTHDAY=15',
      );
    });
  });
}
