import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:desk_agent/core/chat_panel.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routine_form_screen.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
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

    testWidgets('the talk is on the page: in its matter, named; what is typed '
        'stays as the window narrows (Z13)', (tester) async {
      ChatPanelSpec? asked;
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(
          id: 'r1',
          name: 'Hydraulik',
          dueOn: '2026-12-20',
          description: 'Długa 5',
        );
      await _pump(
        tester,
        repo,
        ChatPanelHost(
          build: (spec, {key}) {
            asked = spec;
            return Material(
              key: key,
              child: TextField(key: const Key('talk'), controller: spec.text),
            );
          },
          child: const RoutineDetailScreen(routineId: 'r1'),
        ),
      );
      expect(find.byKey(const Key('routine-talk')), findsNothing);
      expect(asked!.subject, UtteranceSubject.day);
      expect(asked!.leadIn, 'O zadaniu „Hydraulik”:');
      // Its term on top, passed.
      expect(
        find.descendant(
          of: find.byKey(const Key('routine-tile-term')),
          matching: find.text('od 20.12'),
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(const Key('talk')), 'nie wysłane');
      await tester.enterText(
        find.byKey(const Key('routine-description')),
        'Długa 5, piec',
      );
      for (final width in [800.0, 1400.0]) {
        tester.view.physicalSize = Size(width, 1000);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('nie wysłane'), findsOneWidget);
        expect(find.text('Długa 5, piec'), findsOneWidget);
      }
      // The page closed and opened again, as after Back: the talk's text is
      // there, and another task has its own.
      Widget host(String id) => ProviderScope(
        overrides: [routinesRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: id.isEmpty
              ? const SizedBox()
              : ChatPanelHost(
                  build: (spec, {key}) => Material(
                    key: key,
                    child: TextField(
                      key: const Key('talk'),
                      controller: spec.text,
                    ),
                  ),
                  child: RoutineDetailScreen(routineId: id),
                ),
        ),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(host('r1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('talk')), 'na potem');
      await tester.pumpWidget(host(''));
      await tester.pumpAndSettle();
      await tester.pumpWidget(host('r2'));
      await tester.pumpAndSettle();
      expect(find.text('na potem'), findsNothing);
      await tester.pumpWidget(host(''));
      await tester.pumpWidget(host('r1'));
      await tester.pumpAndSettle();
      expect(find.text('na potem'), findsOneWidget);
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
          RoutineStep(
            id: 's1',
            text: 'podgrzać bigos',
            sortOrder: 0,
            recipe: bigos,
          ),
          RoutineStep(
            id: 's2',
            text: 'ugotować kaszę',
            sortOrder: 1,
            done: true,
          ),
        ],
      );

      testWidgets('a click ticks a step and takes the tick back; the '
          'commitment stays open', (tester) async {
        final repo = FakeRoutinesRepository()..detail = meals();
        await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
        expect(find.text('Kroki · 1 z 2'), findsOneWidget);
        await tester.tap(find.byKey(const Key('step-tick-0')));
        await tester.pumpAndSettle();
        expect(find.text('Kroki · 2 z 2'), findsOneWidget);
        await tester.tap(find.byKey(const Key('step-tick-1')));
        await tester.pumpAndSettle();
        expect(find.text('Kroki · 1 z 2'), findsOneWidget);
        expect(
          repo.calls,
          containsAllInOrder(['tick s1 null', 'untick s2 null']),
        );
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
        expect(
          repo.calls,
          containsAllInOrder(['tick s1 null', 'untick s1 null']),
        );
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
        await tester.tap(find.byKey(const Key('step-tick-0')));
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
          final box = find.byKey(const Key('step-tick-0'));
          if (box.evaluate().isNotEmpty) await tester.tap(box);
          await tester.pumpAndSettle();
          expect(repo.calls, isNot(contains(startsWith('tick'))));
        }
        expect(find.byKey(const Key('routine-steps-title')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('routine-steps-title')))
              .data,
          'Kroki',
        );
      });

      testWidgets('a refusal says so and the step stays as it was', (
        tester,
      ) async {
        final repo = FakeRoutinesRepository()
          ..detail = meals()
          ..actionError = RoutineNotFoundException('no such step');
        await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
        await tester.tap(find.byKey(const Key('step-tick-0')));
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

      testWidgets('opened for editing it has the cursor in the name; read '
          'slowly under another page it does not take it (Z8 D2)', (
        tester,
      ) async {
        bool named() => tester
            .widget<TextField>(find.byKey(const Key('routine-name')))
            .focusNode!
            .hasFocus;
        for (final covered in [false, true]) {
          final repo = FakeRoutinesRepository()
            ..detail = sampleRoutine(id: 'r1', name: 'Posiłki')
            ..detailGate = Completer<void>();
          await _pump(
            tester,
            repo,
            RoutineDetailScreen(key: UniqueKey(), routineId: 'r1', edit: true),
            settle: false,
          );
          final nav = tester.state<NavigatorState>(
            find.byType(Navigator).first,
          );
          if (covered) {
            nav.push(
              MaterialPageRoute<void>(builder: (_) => const Text('ustawienia')),
            );
          }
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          repo.detailGate!.complete();
          await tester.pumpAndSettle();
          if (covered) nav.pop();
          await tester.pumpAndSettle();
          expect(named(), !covered);
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('a save keeps the ids, takes a recipe and drops one', (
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
                recipe: bigos,
              ),
              RoutineStep(
                id: 's2',
                text: 'porcja bigosu',
                sortOrder: 1,
                recipeId: 'm1',
                recipe: bigos,
              ),
              RoutineStep(id: 's3', text: 'krem', sortOrder: 2),
            ],
          );
        final diet = FakeDietRepository(
          own: [sampleOwnMeal(id: 'm2', name: 'Zupa krem')],
        );
        await _pump(
          tester,
          repo,
          const RoutineDetailScreen(routineId: 'r1'),
          overrides: [dietRepositoryProvider.overrideWithValue(diet)],
        );
        Future<void> menu(int i, String item) async {
          await tester.tap(find.byKey(Key('routine-step-menu-$i')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(item));
          await tester.pumpAndSettle();
        }

        expect(find.text('Bigos'), findsNWidgets(2));
        await tester.enterText(
          find.byKey(const Key('routine-step-0')),
          'obiad',
        );
        await tester.pump();
        expect(find.text('Bigos'), findsOneWidget);
        await menu(1, 'Odłącz przepis');
        await menu(2, 'Połącz z przepisem');
        await tester.tap(find.text('Zupa krem'));
        await tester.pumpAndSettle();
        expect(find.text('Zupa krem'), findsOneWidget);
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
      await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
      await tester.tap(find.byKey(const Key('routine-step-menu-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Odłącz przepis'));
      await tester.pumpAndSettle();
      expect(find.text('Bigos'), findsOneWidget);
      expect(find.byKey(const Key('routine-save')), findsOneWidget);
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

    testWidgets(
      'Jutro in one move; Powtarzaj goes back to the schedule (Z13)',
      (tester) async {
        final repo = FakeRoutinesRepository();
        await _pump(tester, repo, const RoutineFormScreen());
        await tester.enterText(find.byKey(const Key('routine-name')), 'Farba');
        await tester.tap(find.byKey(const Key('routine-when-tomorrow')));
        await tester.pumpAndSettle();
        expect(find.text('2026-12-23'), findsOneWidget);
        expect(find.byKey(const Key('routine-schedule')), findsNothing);
        await tester.tap(find.byKey(const Key('routine-when-recurring')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('routine-schedule')), findsOneWidget);
        // Another day by the calendar.
        await tester.tap(find.byKey(const Key('routine-when-day')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('28'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(700, 1000);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Farba'), findsOneWidget);
        await tester.tap(find.byKey(const Key('routine-save')));
        await tester.pumpAndSettle();
        expect((repo.lastInput!.term as OneOffTerm).dueOn, '2026-12-28');
      },
    );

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

    testWidgets('an edit of the term asks about the owed day and resolves it', (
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
      await _pump(tester, repo, const RoutineDetailScreen(routineId: 'r1'));
      await tester.tap(find.byKey(const Key('routine-term')));
      await tester.pumpAndSettle();
      expect(find.text('Rachunki'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('routine-monthday')), '15');
      await tester.pump();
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
        'detail r1',
      ]);
      expect(
        (repo.lastPatch!.term as RecurringTerm).rrule,
        'FREQ=MONTHLY;BYMONTHDAY=15',
      );
    });
  });

  group('editing on the page (Z8)', () {
    Finder key(String k) => find.byKey(Key(k));
    String text(WidgetTester t, String k) =>
        t.widget<TextField>(key(k)).controller!.text;
    Routine task({
      String name = 'Hydraulik',
      String? description = 'Długa 5',
      List<RoutineStep> steps = const [
        RoutineStep(id: 's1', text: 'zadzwonić', sortOrder: 0),
      ],
      bool ended = false,
    }) => sampleRoutine(
      id: 'r1',
      name: name,
      dueOn: '2026-12-30',
      description: description,
      steps: steps,
      ended: ended,
    );
    String? unsaved(WidgetTester t) => ProviderScope.containerOf(
      t.element(find.byType(RoutineDetailScreen)),
    ).read(unsavedEditProvider);

    /// The page over another one, so it can be left.
    Future<void> open(WidgetTester t, FakeRoutinesRepository repo) async {
      await _pump(t, repo, const DeskKeys(child: _Under()));
      await t.tap(find.text('otwórz'));
      await t.pumpAndSettle();
    }

    testWidgets('Zapisz shows once something changed; ⌘S sends only that, '
        'also with the cursor in no field', (t) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await _pump(
        t,
        repo,
        const DeskKeys(child: RoutineDetailScreen(routineId: 'r1')),
      );
      expect(key('routine-save'), findsNothing);
      await press(t, LogicalKeyboardKey.keyS, meta: true);
      expect(repo.calls, isNot(contains('edit r1')));

      await t.enterText(key('routine-description'), 'Długa 5\npiec');
      await t.pump();
      expect(key('routine-save'), findsOneWidget);
      expect(unsaved(t), 'Hydraulik');
      await press(t, LogicalKeyboardKey.escape);
      repo
        ..saveAnswers.add(task(description: 'Długa 5\npiec'))
        ..detail = task(description: 'Długa 5\npiec');
      await press(t, LogicalKeyboardKey.keyS, meta: true);
      await t.pumpAndSettle();
      expect(repo.lastPatch!.toMap(), {'description': 'Długa 5\npiec'});
      expect(key('routine-save'), findsNothing);
      expect(unsaved(t), isNull);
      expect(text(t, 'routine-description'), 'Długa 5\npiec');
    });

    testWidgets('a change taken back is no change', (t) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      await t.enterText(key('routine-name'), 'Inny');
      await t.pump();
      expect(key('routine-save'), findsOneWidget);
      await t.enterText(key('routine-name'), 'Hydraulik');
      await t.pump();
      expect(key('routine-save'), findsNothing);
    });

    testWidgets('a step ticked and a change made elsewhere leave the unsaved '
        'text; the save does not undo that change', (t) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      await t.enterText(key('routine-description'), 'mój tekst');
      await t.pump();
      repo.detail = task(name: 'Hydraulik z czatu');
      await t.tap(key('step-tick-0'));
      await t.pumpAndSettle();
      expect(find.text('Kroki · 1 z 1'), findsOneWidget);
      expect(text(t, 'routine-description'), 'mój tekst');
      await t.tap(key('routine-save'));
      await t.pumpAndSettle();
      expect(repo.lastPatch!.toMap(), {'description': 'mój tekst'});
      // Nothing unsaved any more: what the chat wrote shows.
      expect(text(t, 'routine-name'), 'Hydraulik z czatu');
    });

    testWidgets('a refused save keeps the text and says why', (t) async {
      final repo = FakeRoutinesRepository()
        ..detail = task()
        ..saveAnswers.add(RoutineNameTakenException('nazwa zajęta'));
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      await t.enterText(key('routine-name'), 'Piec');
      await t.pump();
      await t.tap(key('routine-save'));
      await t.pumpAndSettle();
      expect(find.text('nazwa zajęta'), findsOneWidget);
      expect(text(t, 'routine-name'), 'Piec');
      expect(key('routine-save'), findsOneWidget);
      await t.enterText(key('routine-name'), '');
      await t.pump();
      await t.tap(key('routine-save'));
      await t.pumpAndSettle();
      expect(find.text('Podaj nazwę.'), findsOneWidget);
    });

    testWidgets('leaving with unsaved text asks: back to it, dropped, or '
        'saved', (t) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await open(t, repo);
      Future<void> leave(String answer) async {
        await t.enterText(key('routine-name'), 'Piec');
        await t.pump();
        await press(t, LogicalKeyboardKey.escape);
        await press(t, LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(key('routine-unsaved'), findsOneWidget);
        await t.tap(
          find.descendant(
            of: key('routine-unsaved'),
            matching: find.text(answer),
          ),
        );
        await t.pumpAndSettle();
      }

      await leave('Wróć');
      expect(text(t, 'routine-name'), 'Piec');
      await leave('Odrzuć');
      expect(find.byType(RoutineDetailScreen), findsNothing);
      expect(repo.calls, isNot(contains('edit r1')));

      await t.tap(find.text('otwórz'));
      await t.pumpAndSettle();
      expect(text(t, 'routine-name'), 'Hydraulik');
      repo.saveAnswers.add(task(name: 'Piec'));
      await leave('Zapisz');
      expect(repo.lastPatch!.toMap(), {'name': 'Piec'});
      expect(find.byType(RoutineDetailScreen), findsNothing);
    });

    testWidgets('the section shown, picked again, does not drop unsaved text', (
      t,
    ) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await open(t, repo);
      await t.enterText(key('routine-name'), 'Piec');
      await t.pump();
      await press(t, LogicalKeyboardKey.digit1, meta: true);
      await t.pumpAndSettle();
      expect(text(t, 'routine-name'), 'Piec');
      await t.tap(key('routine-discard'));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.digit1, meta: true);
      await t.pumpAndSettle();
      expect(find.byType(RoutineDetailScreen), findsNothing);
    });

    test('a page saved over another with its own edit leaves that one '
        'guarded', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final edits = c.read(unsavedEditsProvider.notifier);
      markUnsaved(edits, 'a', 'Zadanie A');
      markUnsaved(edits, 'b', 'Zadanie B');
      expect(c.read(unsavedEditProvider), 'Zadanie B');
      markUnsaved(edits, 'b', null);
      expect(c.read(unsavedEditProvider), 'Zadanie A');
      markUnsaved(edits, 'a', null);
      expect(c.read(unsavedEditProvider), isNull);
    });

    testWidgets('Zrobione asks about unsaved text first', (t) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      await t.enterText(key('routine-description'), 'mój tekst');
      await t.pump();
      await t.tap(key('routine-done'));
      await t.pumpAndSettle();
      expect(repo.calls, isNot(contains(startsWith('resolve'))));
      repo.saveAnswers.add(task(description: 'mój tekst'));
      await t.tap(key('routine-unsaved-save'));
      await t.pumpAndSettle();
      expect(
        repo.calls,
        containsAllInOrder(['edit r1', 'resolve r1 null done']),
      );
    });

    testWidgets('steps are added, written and removed in place', (t) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      await t.tap(key('routine-add-step'));
      await t.pumpAndSettle();
      // An empty row is not a change yet.
      expect(key('routine-save'), findsNothing);
      await t.enterText(key('routine-step-1'), 'umówić dzień');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(key('routine-step-2'), findsOneWidget);
      await t.tap(key('routine-step-menu-0'));
      await t.pumpAndSettle();
      await t.tap(find.text('Usuń krok'));
      await t.pumpAndSettle();
      await t.tap(key('routine-save'));
      await t.pumpAndSettle();
      expect(repo.lastPatch!.toMap(), {
        'steps': ['umówić dzień'],
      });
    });

    testWidgets('E puts the cursor after the name, selecting nothing; Tab goes '
        'from step to step', (t) async {
      final repo = FakeRoutinesRepository()
        ..detail = task(
          steps: const [
            RoutineStep(id: 's1', text: 'jeden', sortOrder: 0),
            RoutineStep(id: 's2', text: 'dwa', sortOrder: 1),
          ],
        );
      await _pump(
        t,
        repo,
        const DeskKeys(child: RoutineDetailScreen(routineId: 'r1')),
      );
      await press(t, LogicalKeyboardKey.keyE);
      await t.pumpAndSettle();
      final name = t.widget<TextField>(key('routine-name'));
      expect(name.focusNode!.hasFocus, isTrue);
      expect(
        name.controller!.selection,
        const TextSelection.collapsed(offset: 9),
      );
      bool on(int i) =>
          t.widget<TextField>(key('routine-step-$i')).focusNode!.hasFocus;
      await t.tap(key('routine-step-0'));
      await t.pump();
      await press(t, LogicalKeyboardKey.tab);
      expect(on(1), isTrue);
      await press(t, LogicalKeyboardKey.tab, shift: true);
      expect(on(0), isTrue);
    });

    testWidgets('the hour picked while the task is read again is kept', (
      t,
    ) async {
      final repo = FakeRoutinesRepository()..detail = task();
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      await t.tap(key('routine-term'));
      await t.pumpAndSettle();
      await t.tap(key('routine-time'));
      await t.pumpAndSettle();
      repo.detail = task(name: 'Hydraulik z czatu');
      ProviderScope.containerOf(
        t.element(find.byType(RoutineDetailScreen)),
      ).invalidate(routineDetailProvider('r1'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(text(t, 'routine-name'), 'Hydraulik z czatu');
      await t.tap(key('routine-save'));
      await t.pumpAndSettle();
      expect(repo.lastPatch!.toMap(), {'start_time': '09:00'});
    });

    testWidgets('a new one written is not left without asking', (t) async {
      final repo = FakeRoutinesRepository();
      await _pump(t, repo, const _Under());
      final nav = t.state<NavigatorState>(find.byType(Navigator).last);
      nav.push(
        MaterialPageRoute<void>(builder: (_) => const RoutineFormScreen()),
      );
      await t.pumpAndSettle();
      await t.enterText(key('routine-description'), 'klucz');
      await t.pump();
      await nav.maybePop();
      await t.pumpAndSettle();
      expect(key('routine-unsaved'), findsOneWidget);
      await t.tap(find.text('Wróć'));
      await t.pumpAndSettle();
      expect(text(t, 'routine-description'), 'klucz');
      await nav.maybePop();
      await t.pumpAndSettle();
      await t.tap(key('routine-unsaved-discard'));
      await t.pumpAndSettle();
      expect(find.byType(RoutineFormScreen), findsNothing);
    });

    testWidgets('an older personal-agent: no description to write', (t) async {
      final repo = FakeRoutinesRepository()..detail = task(description: null);
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      expect(key('routine-name'), findsOneWidget);
      expect(key('routine-description'), findsNothing);
    });

    testWidgets('one that ended is only shown', (t) async {
      final repo = FakeRoutinesRepository()..detail = task(ended: true);
      await _pump(t, repo, const RoutineDetailScreen(routineId: 'r1'));
      expect(key('routine-name'), findsNothing);
      expect(key('routine-step-0'), findsNothing);
      expect(key('routine-add-step'), findsNothing);
      expect(find.text('Długa 5'), findsOneWidget);
    });

    testWidgets('a new one is created with its description', (t) async {
      final repo = FakeRoutinesRepository();
      await _pump(t, repo, const RoutineFormScreen());
      await t.enterText(key('routine-name'), 'Strych');
      await t.enterText(key('routine-description'), 'klucz u sąsiada');
      await t.tap(find.text('Kiedyś'));
      await t.pump();
      await t.tap(key('routine-save'));
      await t.pumpAndSettle();
      expect(repo.lastInput!.toCreateMap()['description'], 'klucz u sąsiada');
    });
  });
}

class _Under extends ConsumerWidget {
  const _Under();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(selectedSectionProvider);
    return Navigator(
      key: ref.watch(sectionNavigatorKeysProvider)[section],
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RoutineDetailScreen(routineId: 'r1'),
              ),
            ),
            child: const Text('otwórz'),
          ),
        ),
      ),
    );
  }
}
