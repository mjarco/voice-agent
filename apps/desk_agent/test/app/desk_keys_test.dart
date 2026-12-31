import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/menu_bar/window_mode.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/desk_shortcuts.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/core/text_size.dart';
import 'package:desk_agent/features/agenda/agenda_screen.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/features/today/today_screen.dart';
import 'package:desk_agent/main.dart';

import 'keys.dart';

Future<ProviderContainer> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1180, 800 - 28);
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
  testWidgets('⌘1…⌘9 and Ctrl + first letter switch sections (A24 D1, F5 D3)', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    DeskSection shown() => activeTabContainer(container).read(selectedSectionProvider);

    await press(tester, LogicalKeyboardKey.digit3, meta: true);
    expect(shown(), DeskSection.sprawy);
    await press(tester, LogicalKeyboardKey.digit8, meta: true);
    expect(shown(), DeskSection.miejsca);
    await press(tester, LogicalKeyboardKey.digit9, meta: true);
    expect(shown(), DeskSection.pliki);

    // Twelve sections fit the window's first size, Settings too: the rail
    // does not scroll. 800 is the window with its title bar of 28.
    final settings = tester.getRect(find.byTooltip('Ustawienia'));
    expect(settings.bottom, lessThanOrEqualTo(800 - 28));

    for (final entry in sectionLetters.entries) {
      await press(tester, entry.value, control: true);
      expect(shown(), entry.key, reason: 'Ctrl+${entry.value.keyLabel}');
    }
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      DeskSection.values.last.index,
    );
  });

  testWidgets('in a text field Ctrl + a section letter switches too (A28 D1), '
      'other Ctrl keys stay the field\'s', (tester) async {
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

    // ⌃E is no section's letter: on macOS the cursor goes to the line's end.
    await press(tester, LogicalKeyboardKey.keyE, control: true);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.dzis);
    expect(field.selection.baseOffset, 11);

    // ⌃S is Sprawy's letter: it switches, the field's focus or not.
    await press(tester, LogicalKeyboardKey.keyS, control: true);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.sprawy);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('⌘+ ⌘− ⌘0 change the text size and keep it (A28 D2)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = await pumpApp(tester);
    double scale() => MediaQuery.of(
      tester.element(find.byType(HomeShell)),
    ).textScaler.scale(1);
    expect(scale(), 1.0);

    await press(tester, LogicalKeyboardKey.equal, meta: true);
    expect(scale(), 1.1);
    await press(tester, LogicalKeyboardKey.equal, meta: true, shift: true);
    expect(scale(), 1.2);
    await press(tester, LogicalKeyboardKey.minus, meta: true);
    expect(scale(), 1.1);
    expect(
      (await SharedPreferences.getInstance()).getDouble(
        TextSizeController.prefsKey,
      ),
      1.1,
    );
    await press(tester, LogicalKeyboardKey.digit0, meta: true);
    expect(scale(), 1.0);
    expect(container.read(textSizeProvider), 1.0);
  });

  testWidgets('⌘[ goes back to the page under, then to the section shown '
      'before (A28 D3)', (tester) async {
    final container = await pumpApp(tester);
    DeskSection shown() => activeTabContainer(container).read(selectedSectionProvider);

    await press(tester, LogicalKeyboardKey.digit3, meta: true);
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    await press(tester, LogicalKeyboardKey.digit5, meta: true);
    expect(shown(), DeskSection.rozmowy);

    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(shown(), DeskSection.sprawy);
    // A section comes back on its first screen (A18 D1): Settings, opened
    // over Sprawy, was dropped by the switch.
    expect(find.byType(SettingsScreen), findsNothing);
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    expect(find.byType(SettingsScreen), findsOneWidget);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(shown(), DeskSection.sprawy);

    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(shown(), DeskSection.dzis);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(shown(), DeskSection.dzis);
  });

  testWidgets('Tab puts the cursor on the first row, then goes round the '
      'reactions of the row under it; ↓ and Esc give the focus back '
      '(A28 D4, A29)', (tester) async {
    await pumpApp(tester);
    final pressed = <String>[];
    Widget row(int i) => KeyRow(
      index: i,
      id: 'r$i',
      child: Row(
        children: [
          Text('wiersz $i'),
          TextButton(onPressed: () => pressed.add('a$i'), child: Text('a$i')),
          TextButton(onPressed: () => pressed.add('b$i'), child: Text('b$i')),
        ],
      ),
    );
    Navigator.of(tester.element(find.byType(TodayScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => ShortcutScope(
          child: Scaffold(
            body: Column(
              children: [
                TextButton(onPressed: () {}, child: const Text('nagłówek')),
                row(0),
                row(1),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    String? focused() {
      final c = FocusManager.instance.primaryFocus?.context;
      if (c == null) return null;
      final t = find
          .descendant(of: find.byWidget(c.widget), matching: find.byType(Text))
          .evaluate();
      return t.isEmpty ? null : (t.first.widget as Text).data;
    }

    KeyListController list() =>
        KeyListScope.maybeOf(tester.element(find.text('wiersz 0')))!;
    // No cursor: Tab puts it on the first row, never on the header (A29).
    await press(tester, LogicalKeyboardKey.tab);
    expect(list().cursorId, 'r0');
    // No button took the focus: it is still the page's or the window's.
    final f = FocusManager.instance.primaryFocus;
    expect(f is FocusScopeNode || f?.debugLabel == 'desk window', isTrue);
    await press(tester, LogicalKeyboardKey.tab);
    expect(focused(), 'a0');
    // The cursor on row 1: Tab goes a1, b1, a1; ⇧Tab back to b1.
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.tab);
    expect(focused(), 'a1');
    await press(tester, LogicalKeyboardKey.tab);
    expect(focused(), 'b1');
    await press(tester, LogicalKeyboardKey.tab);
    expect(focused(), 'a1');
    await press(tester, LogicalKeyboardKey.tab, shift: true);
    expect(focused(), 'b1');
    // Space presses the reaction, not the row's done.
    await press(tester, LogicalKeyboardKey.space);
    expect(pressed, ['b1']);

    // ↑ moves the cursor and takes the focus off the button.
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(), isNot('b1'));
    await press(tester, LogicalKeyboardKey.tab);
    expect(focused(), 'a0');
    // Esc gives the focus back and stays on the page.
    await press(tester, LogicalKeyboardKey.escape);
    expect(focused(), isNot('a0'));
    expect(find.text('nagłówek'), findsOneWidget);
  });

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

  testWidgets('⌘[ to another section waits for an unsaved edit', (tester) async {
    await pumpApp(tester);
    await press(tester, LogicalKeyboardKey.digit2, meta: true);
    final agenda = find.byType(AgendaScreen).hitTestable();
    expect(agenda, findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(agenda));
    container.read(unsavedEditsProvider.notifier).state = {'f': 'miejsce'};
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(agenda, findsOneWidget);
    expect(find.textContaining('edycję: miejsce'), findsOneWidget);
    container.read(unsavedEditsProvider.notifier).state = const {};
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(agenda, findsNothing);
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
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.sprawy);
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

  testWidgets('C makes a new thing and E edits: the row under the cursor, '
      'else the page; in a text field both are letters (Z7 D1)', (
    tester,
  ) async {
    await pumpApp(tester);
    final did = <String>[];
    Navigator.of(tester.element(find.byType(TodayScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => ShortcutScope(
          onNew: () => did.add('new'),
          onEdit: () => did.add('page'),
          child: Scaffold(
            body: Column(
              children: [
                KeyRow(
                  index: 0,
                  id: 'a',
                  onEdit: () => did.add('row a'),
                  child: const Text('a'),
                ),
                const KeyRow(index: 1, id: 'b', child: Text('b')),
                const TextField(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyC);
    await press(tester, LogicalKeyboardKey.keyE);
    expect(did, ['new', 'page']);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.keyE);
    expect(did.last, 'row a');
    // A row with nothing to edit: E does not fall to the page behind it.
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.keyE);
    expect(did, ['new', 'page', 'row a']);

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyC);
    await press(tester, LogicalKeyboardKey.keyE);
    expect(did, ['new', 'page', 'row a']);
  });

  test('the table: each key once, only the list keys yield to text', () {
    final keys = deskShortcuts.map((s) => s.keys).toList();
    expect(keys.toSet().length, keys.length);
    // The sections' digits and letters, then the rest (⌘⇧N among them); the
    // tabs' five (Z2 D7), ⌘] (D8), ← → of Agenda (Z4), C and E (Z7), and
    // ⌘S (Z8) and P (Z11).
    expect(deskShortcuts.length, 9 + 12 + 24 + 5 + 1 + 2 + 2 + 1 + 1);
    for (final s in deskShortcuts) {
      final list = s.group == DeskShortcutGroup.list;
      expect(s.intent.yieldsToText, list, reason: s.keys);
      // A held Enter, Space, ⌘⌫, ⌘↩ or ⌘C acts once; the arrows may
      // repeat (D6; ⌘↩ since A29's review, ⌘C A33).
      final once = const {
        DeskCommand.open,
        DeskCommand.done,
        DeskCommand.delete,
        DeskCommand.submit,
        DeskCommand.save,
        DeskCommand.copyItem,
        DeskCommand.newTab,
        DeskCommand.closeTab,
        DeskCommand.reopenTab,
        DeskCommand.edit,
        DeskCommand.notDone,
      }.contains(s.intent.command) || s.intent.byLetter;
      expect(s.activator.includeRepeats, !once, reason: s.keys);
    }
    expect(debugDefaultTargetPlatformOverride, isNull);
  });
}
