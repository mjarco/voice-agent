import 'dart:async';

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
import 'package:desk_agent/features/diet/diet_providers.dart';

import '../../../app/keys.dart';
import '../../diet/fake_diet_repository.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeRoutinesRepository repo,
  Widget home, {
  List<Override> overrides = const [],
  bool settle = true,
}) async {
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
        ...overrides,
      ],
      child: MaterialApp(home: home),
    ),
  );
  if (settle) await tester.pumpAndSettle();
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

    group('steps (Z5)', () {
      const bigos = (id: 'm1', name: 'Bigos');
      Routine meals({
        String? stepsFor,
        RoutineStatus status = RoutineStatus.active,
        bool ended = false,
      }) => sampleRoutine(
        id: 'r1',
        name: 'Posiłki',
        dueOn: stepsFor == null ? '2026-12-28' : null,
        stepsFor: stepsFor,
        status: status,
        ended: ended,
        steps: const [
          RoutineStep(id: 's1', text: 'podgrzać bigos', sortOrder: 0, recipe: bigos),
          RoutineStep(id: 's2', text: 'ugotować kaszę', sortOrder: 1, done: true),
        ],
      );

      testWidgets('a click ticks a step and takes the tick back; the '
          'commitment stays open', (tester) async {
        final repo = FakeRoutinesRepository()..detail = meals();
        await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
        expect(find.text('Kroki · 1 z 2'), findsOneWidget);
        await tester.tap(find.text('podgrzać bigos'));
        await tester.pumpAndSettle();
        expect(find.text('Kroki · 2 z 2'), findsOneWidget);
        await tester.tap(find.text('ugotować kaszę'));
        await tester.pumpAndSettle();
        expect(find.text('Kroki · 1 z 2'), findsOneWidget);
        expect(repo.calls, containsAllInOrder(['tick s1 null', 'untick s2 null']));
        expect(repo.calls, isNot(contains(startsWith('resolve'))));
        expect(find.byKey(const Key('routine-done')), findsOneWidget);
      });

      testWidgets('↓ Space ticks, Enter opens the recipe, a step without one '
          'opens nothing', (tester) async {
        final repo = FakeRoutinesRepository()..detail = meals();
        await _pump(
          tester,
          repo,
          const DeskKeys(child: RoutineDetailScreen(routineId: 'r1')),
        );
        PageRequest? asked() => ProviderScope.containerOf(
          tester.element(find.byType(RoutineDetailScreen)),
        ).read(pageRequestProvider);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.space);
        await press(tester, LogicalKeyboardKey.space);
        expect(repo.calls, containsAllInOrder(['tick s1 null', 'untick s1 null']));
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.enter);
        expect(asked(), isNull);
        await press(tester, LogicalKeyboardKey.arrowUp);
        await press(tester, LogicalKeyboardKey.enter);
        expect((asked()! as RecipePageRequest).id, 'm1');
      });

      testWidgets('the recipe link opens it and ticks nothing', (tester) async {
        final repo = FakeRoutinesRepository()..detail = meals();
        await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
        await tester.tap(find.text('Bigos'));
        await tester.pump();
        final asked = ProviderScope.containerOf(
          tester.element(find.byType(RoutineDetailScreen)),
        ).read(pageRequestProvider);
        expect((asked! as RecipePageRequest).id, 'm1');
        expect(repo.calls, isNot(contains(startsWith('tick'))));
      });

      testWidgets('of a routine they are of its occurrence', (tester) async {
        final repo = FakeRoutinesRepository()
          ..detail = meals(stepsFor: '2026-12-31');
        await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
        expect(find.text('Kroki · na 2026-12-31 · 1 z 2'), findsOneWidget);
        await tester.tap(find.text('podgrzać bigos'));
        await tester.pumpAndSettle();
        expect(repo.calls, contains('tick s1 2026-12-31'));
      });

      testWidgets('paused, over or from an older personal-agent: only shown', (
        tester,
      ) async {
        for (final r in [
          meals(status: RoutineStatus.paused),
          meals(ended: true),
          sampleRoutine(
            dueOn: '2026-12-28',
            steps: const [RoutineStep(text: 'podgrzać bigos', sortOrder: 0)],
          ),
        ]) {
          final repo = FakeRoutinesRepository()..detail = r;
          await _pump(
            tester,
            repo,
            RoutineDetailScreen(key: UniqueKey(), routineId: 'r1'),
          );
          await tester.tap(find.text('podgrzać bigos'));
          await tester.pumpAndSettle();
          expect(repo.calls, isNot(contains(startsWith('tick'))));
        }
        expect(find.text('Kroki'), findsOneWidget);
      });

      testWidgets('a refusal says so and the step stays as it was', (
        tester,
      ) async {
        final repo = FakeRoutinesRepository()
          ..detail = meals()
          ..actionError = RoutineNotFoundException('no such step');
        await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
        await tester.tap(find.text('podgrzać bigos'));
        await tester.pumpAndSettle();
        expect(find.text('Nie zapisano: no such step'), findsOneWidget);
        expect(find.text('Kroki · 1 z 2'), findsOneWidget);
      });

      testWidgets('Enter in the last step adds the next one and goes there; '
          'in an empty last one it adds nothing (Z7 D2)', (tester) async {
        await _pump(
          tester,
          FakeRoutinesRepository(),
          const RoutineFormScreen(),
        );
        Finder step(int i) => find.byKey(Key('routine-step-$i'));
        await tester.scrollUntilVisible(
          step(0),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(step(0), 'Torba');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(step(1), findsOneWidget);
        expect(tester.widget<TextField>(step(1)).focusNode!.hasFocus, isTrue);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(step(2), findsNothing);
      });

      testWidgets('Enter goes on to the step below; a step deleted above '
          'leaves the cursor where it was (Z7 D6)', (tester) async {
        await _pump(
          tester,
          FakeRoutinesRepository(),
          const RoutineFormScreen(),
        );
        Finder step(int i) => find.byKey(Key('routine-step-$i'));
        bool focused(int i) =>
            tester.widget<TextField>(step(i)).focusNode!.hasFocus;
        await tester.scrollUntilVisible(
          step(0),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        for (final (i, text) in ['Torba', 'Buty', 'Woda'].indexed) {
          await tester.enterText(step(i), text);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
        }
        await tester.showKeyboard(step(0));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(focused(1), isTrue);
        expect(step(4), findsNothing);

        await tester.tap(find.byTooltip('Usuń krok').first);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(step(0)).controller!.text, 'Buty');
        await tester.showKeyboard(step(0));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(focused(1), isTrue);
      });

      testWidgets('read slowly, the form does not open over another page, and '
          'closed it does not come back (Z7 D6)', (tester) async {
        final repo = FakeRoutinesRepository()
          ..detail = sampleRoutine(id: 'r1', name: 'Posiłki')
          ..detailGate = Completer<void>();
        await _pump(
          tester,
          repo,
          const RoutineDetailScreen(routineId: 'r1', edit: true),
          settle: false,
        );
        final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
        nav.push(
          MaterialPageRoute<void>(builder: (_) => const Text('ustawienia')),
        );
        // The page under it still shows its spinner.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        repo.detailGate!.complete();
        await tester.pumpAndSettle();
        expect(find.text('ustawienia'), findsOneWidget);
        expect(find.byType(RoutineFormScreen), findsNothing);
        nav.pop();
        await tester.pumpAndSettle();
        expect(find.byType(RoutineFormScreen), findsNothing);
      });

      testWidgets('opened for editing it shows the form at once (Z7 D1)', (
        tester,
      ) async {
        final repo = FakeRoutinesRepository()
          ..detail = sampleRoutine(id: 'r1', name: 'Posiłki');
        await _pump(
          tester,
          repo,
          const RoutineDetailScreen(routineId: 'r1', edit: true),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RoutineFormScreen), findsOneWidget);
      });

      testWidgets('the form keeps the ids, takes a recipe and drops one', (
        tester,
      ) async {
        final repo = FakeRoutinesRepository()
          ..detail = sampleRoutine(
            id: 'r1',
            name: 'Posiłki',
            steps: const [
              RoutineStep(id: 's1', text: 'podgrzać bigos', sortOrder: 0, recipe: bigos),
              RoutineStep(id: 's2', text: 'porcja bigosu', sortOrder: 1, recipeId: 'm1', recipe: bigos),
              RoutineStep(id: 's3', text: 'krem', sortOrder: 2),
            ],
          );
        final diet = FakeDietRepository(
          own: [sampleOwnMeal(id: 'm2', name: 'Zupa krem')],
        );
        await _pump(
          tester,
          repo,
          const RoutineFormScreen(editId: 'r1'),
          overrides: [dietRepositoryProvider.overrideWithValue(diet)],
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('routine-step-2')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Przepis z nazwy: Bigos'), findsOneWidget);
        expect(find.text('Przepis: Bigos'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('routine-step-0')), 'obiad');
        await tester.pump();
        expect(find.text('Przepis z nazwy: Bigos'), findsNothing);
        await tester.tap(find.byKey(const Key('routine-step-unlink-1')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('routine-step-recipe-2')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Zupa krem'));
        await tester.pumpAndSettle();
        expect(find.text('Przepis: Zupa krem'), findsOneWidget);
        await tester.tap(find.byKey(const Key('routine-save')));
        await tester.pumpAndSettle();
        expect(repo.lastPatch!.toMap(), {
          'steps': [
            {'id': 's1', 'text': 'obiad', 'recipe_id': ''},
            {'id': 's2', 'text': 'porcja bigosu', 'recipe_id': ''},
            {'id': 's3', 'text': 'krem', 'recipe_id': 'm2'},
          ],
        });
      });
    });

    testWidgets('a recipe taken off stays when the step names it (Z5)', (
      tester,
    ) async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(
          id: 'r1',
          name: 'Posiłki',
          steps: const [
            RoutineStep(
              id: 's1',
              text: 'podgrzać bigos',
              sortOrder: 0,
              recipeId: 'm1',
              recipe: (id: 'm1', name: 'Bigos'),
            ),
          ],
        );
      await _pump(tester, repo, const RoutineFormScreen(editId: 'r1'));
      await tester.scrollUntilVisible(
        find.byKey(const Key('routine-step-0')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('routine-step-unlink-0')));
      await tester.pump();
      expect(find.text('Przepis z nazwy: Bigos'), findsOneWidget);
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
