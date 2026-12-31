import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/not_done.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

void main() {
  late FakeRoutinesRepository repo;
  late int stored;

  Finder key(String k) => find.byKey(Key(k));
  final panel = key('not-done-panel');

  Future<void> open(
    WidgetTester t,
    RoutineKind kind, {
    String day = '2026-12-31',
    Future<bool> Function()? before,
  }) async {
    repo = FakeRoutinesRepository();
    stored = 0;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          routinesRepositoryProvider.overrideWithValue(repo),
          routinesClockProvider.overrideWithValue(
            () => DateTime(2026, 12, 31, 9),
          ),
        ],
        child: MaterialApp(
          home: DeskKeys(
            child: ShortcutScope(
              child: Scaffold(
                body: ListView(
                  children: [
                    KeyRow(
                      index: 0,
                      id: 'r1',
                      child: Row(
                        children: [
                          const SizedBox(width: 300, child: Text('Zadanie')),
                          NotDoneButton(
                            key: const Key('b'),
                            routineId: 'r1',
                            name: 'Zadanie',
                            kind: kind,
                            scheduledFor: day,
                            before: before,
                            onStored: () => stored++,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<TestGesture> hover(WidgetTester t) async {
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(5, 500));
    await mouse.moveTo(t.getCenter(key('b')));
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    return mouse;
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pumpAndSettle();
  }

  testWidgets('a click on a repeating task drops its day with no reason, and '
      'Cofnij brings it back', (t) async {
    await open(t, RoutineKind.recurring);
    await t.tap(key('b'));
    await t.pumpAndSettle();
    expect(repo.calls, ['resolve r1 2026-12-31 skipped']);
    expect(find.text('Pominięte: Zadanie'), findsOneWidget);
    expect(stored, 1);
    await t.tap(find.text('Cofnij'));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'unresolve r1 2026-12-31');
    expect(stored, 2);
  });

  testWidgets('the pointer over it shows the reasons, none chosen, and '
      'leaving hides them', (t) async {
    await open(t, RoutineKind.recurring);
    final mouse = await hover(t);
    expect(panel, findsOneWidget);
    expect(
      t.widget<ChoiceChip>(key('not-done-reason-none')).selected,
      isTrue,
    );
    await mouse.moveTo(t.getCenter(key('not-done-reason-forgot')));
    await t.pump(const Duration(milliseconds: 500));
    expect(panel, findsOneWidget);
    await mouse.moveTo(const Offset(5, 590));
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(panel, findsNothing);
    expect(repo.calls, isEmpty);
  });

  testWidgets('a reason picked holds the panel and goes with the click on the '
      'button', (t) async {
    await open(t, RoutineKind.recurring);
    final mouse = await hover(t);
    await t.tap(key('not-done-reason-no_time'));
    await mouse.moveTo(const Offset(5, 590));
    await t.pump(const Duration(milliseconds: 500));
    expect(panel, findsOneWidget);
    await t.tap(key('b'));
    await t.pumpAndSettle();
    expect(repo.calls, ['resolve r1 2026-12-31 skipped (no_time)']);
    expect(panel, findsNothing);
  });

  testWidgets('a one-off: the click asks for the day; tomorrow and back', (
    t,
  ) async {
    await open(t, RoutineKind.oneOff);
    await t.tap(key('b'));
    await t.pumpAndSettle();
    expect(repo.calls, isEmpty);
    await t.tap(key('not-done-reason-other'));
    await t.pumpAndSettle();
    await t.enterText(key('not-done-text'), 'pada');
    await t.tap(key('not-done-in-1'));
    await t.pumpAndSettle();
    expect(repo.calls, ['postpone r1 2027-01-01 (other pada)']);
    expect(find.text('Przełożone na 01.01: Zadanie'), findsOneWidget);
    await t.tap(find.text('Cofnij'));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'undo postpone r1');
  });

  testWidgets('a one-off of a day ahead is offered only later days', (t) async {
    await open(t, RoutineKind.oneOff, day: '2027-01-03');
    await t.tap(key('b'));
    await t.pumpAndSettle();
    expect(key('not-done-in-1'), findsNothing);
    expect(key('not-done-in-3'), findsNothing);
    expect(key('not-done-in-7'), findsOneWidget);
  });

  testWidgets('a someday task is let go', (t) async {
    await open(t, RoutineKind.someday);
    await t.tap(key('b'));
    await t.pumpAndSettle();
    expect(repo.calls, ['resolve r1 null skipped']);
    expect(find.text('Odpuszczone: Zadanie'), findsOneWidget);
  });

  testWidgets('P on the row opens it, arrows and Enter pick, Esc closes and '
      'the list keys work again', (t) async {
    await open(t, RoutineKind.recurring);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.keyP);
    expect(panel, findsOneWidget);
    await press(t, LogicalKeyboardKey.arrowRight);
    await press(t, LogicalKeyboardKey.enter);
    expect(
      t.widget<ChoiceChip>(key('not-done-reason-no_time')).selected,
      isTrue,
    );
    await press(t, LogicalKeyboardKey.escape);
    expect(panel, findsNothing);
    expect(repo.calls, isEmpty);
    await press(t, LogicalKeyboardKey.keyP);
    expect(panel, findsOneWidget);
    expect(
      t.widget<ChoiceChip>(key('not-done-reason-none')).selected,
      isTrue,
    );
  });

  testWidgets('unsaved text not settled: nothing is sent', (t) async {
    await open(t, RoutineKind.recurring, before: () async => false);
    await t.tap(key('b'));
    await t.pumpAndSettle();
    expect(repo.calls, isEmpty);
  });

  testWidgets('a refusal says why', (t) async {
    await open(t, RoutineKind.recurring);
    repo.actionError = Exception('nie');
    await t.tap(key('b'));
    await t.pumpAndSettle();
    expect(find.textContaining('Nie zapisano'), findsOneWidget);
    expect(stored, 1);
  });
}
