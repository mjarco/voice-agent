import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/menu_bar/window_mode.dart';
import 'package:desk_agent/core/shortcuts/desk_shortcuts.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/features/today/today_screen.dart';
import 'package:desk_agent/main.dart';

import 'keys.dart';

Future<ProviderContainer> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1180, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('⌘1…⌘8 and Ctrl + first letter switch sections (A24 D1)', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    DeskSection shown() => container.read(selectedSectionProvider);

    await press(tester, LogicalKeyboardKey.digit3, meta: true);
    expect(shown(), DeskSection.sprawy);
    await press(tester, LogicalKeyboardKey.digit8, meta: true);
    expect(shown(), DeskSection.miejsca);

    for (final entry in sectionLetters.entries) {
      await press(tester, entry.value, control: true);
      expect(shown(), entry.key, reason: 'Ctrl+${entry.value.keyLabel}');
    }
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      DeskSection.miejsca.index,
    );
  });

  testWidgets('in a text field Ctrl + letter is the field\'s own key, ⌘1 still '
      'switches', (tester) async {
    final container = await pumpApp(tester);
    final field = TextEditingController(text: 'ala ma kota');
    addTearDown(field.dispose);
    Navigator.of(tester.element(find.byType(TodayScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            Scaffold(body: TextField(controller: field, autofocus: true)),
      ),
    );
    await tester.pumpAndSettle();
    field.selection = const TextSelection.collapsed(offset: 7);
    await tester.pump();

    // ⌃A: on macOS the cursor goes to the line's start; the section stays.
    await press(tester, LogicalKeyboardKey.keyA, control: true);
    expect(container.read(selectedSectionProvider), DeskSection.dzis);
    expect(field.selection, const TextSelection.collapsed(offset: 0));

    // ⌃S has no use in the field, and still does not switch (the rule is
    // the focus, not the key).
    await press(tester, LogicalKeyboardKey.keyS, control: true);
    expect(container.read(selectedSectionProvider), DeskSection.dzis);

    await press(tester, LogicalKeyboardKey.digit2, meta: true);
    expect(container.read(selectedSectionProvider), DeskSection.agenda);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('⌘, opens Settings beside the rail, once', (tester) async {
    await pumpApp(tester);
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    expect(find.byType(SettingsScreen).hitTestable(), findsOneWidget);
    expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);

    await press(tester, LogicalKeyboardKey.comma, meta: true);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(
      find.text('Najpierw połącz z personal-agent').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('Esc stops an answer first, then leaves the field, then goes '
      'back (D9)', (tester) async {
    await pumpApp(tester);
    var answering = true;
    var stops = 0;
    Navigator.of(tester.element(find.byType(TodayScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => ShortcutScope(
          stopAnswer: () {
            if (!answering) return false;
            answering = false;
            stops++;
            return true;
          },
          child: const Scaffold(
            body: Column(children: [Text('Wątek'), TextField(autofocus: true)]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await press(tester, LogicalKeyboardKey.escape);
    expect(stops, 1);
    expect(find.text('Wątek'), findsOneWidget);

    // The field has the cursor and a draft: Esc leaves the field, the text
    // and the page stay.
    await tester.enterText(find.byType(TextField), 'szkic');
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Wątek'), findsOneWidget);
    expect(find.text('szkic'), findsOneWidget);
    expect(focusInText(), isFalse);

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Wątek'), findsNothing);
    expect(
      find.text('Najpierw połącz z personal-agent').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('in the popover ⌘3 opens the full window on Sprawy; ⌘N does '
      'nothing there (A24 D1, D5)', (tester) async {
    final container = await pumpApp(tester);
    container.read(windowModeProvider.notifier).state = DeskWindowMode.popover;
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyN, meta: true);
    expect(container.read(windowModeProvider), DeskWindowMode.popover);
    await press(tester, LogicalKeyboardKey.digit3, meta: true);
    expect(container.read(windowModeProvider), DeskWindowMode.full);
    expect(container.read(selectedSectionProvider), DeskSection.sprawy);
  });

  testWidgets('⌘/ lists every shortcut', (tester) async {
    await pumpApp(tester);
    await press(tester, LogicalKeyboardKey.slash, meta: true);
    expect(find.byType(ShortcutList), findsOneWidget);
    for (final keys in [
      '⌘1',
      '⌃D',
      '⌘N',
      '⌘L',
      '⌘R',
      '⌘[',
      'Esc',
      '↑',
      'Spacja',
      '⌘⌫',
      '⇧⌘C',
      '⌘,',
      '⌘/',
    ]) {
      expect(find.text(keys), findsWidgets, reason: keys);
    }
    // While the list is open, a section key does not reach the window.
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(ShortcutList), findsNothing);
  });

  test('the table: each key once, the Ctrl family yields to text', () {
    final keys = deskShortcuts.map((s) => s.keys).toList();
    expect(keys.toSet().length, keys.length);
    expect(deskShortcuts.length, 8 + 8 + 13);
    for (final s in deskShortcuts) {
      final ctrl = s.group == DeskShortcutGroup.sectionsByControl;
      final list = s.group == DeskShortcutGroup.list;
      expect(s.intent.yieldsToText, ctrl || list, reason: s.keys);
      // A held Enter, Space or ⌘⌫ acts once; the arrows may repeat (D6).
      final once = const {
        DeskCommand.open,
        DeskCommand.done,
        DeskCommand.delete,
      }.contains(s.intent.command);
      expect(s.activator.includeRepeats, !once,
          reason: s.keys);
    }
    expect(debugDefaultTargetPlatformOverride, isNull);
  });
}
