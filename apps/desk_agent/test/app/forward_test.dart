import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/features/today/today_screen.dart';

import 'desk_tabs_test.dart' show pumpTabs;
import 'keys.dart';

/// ⌘] forward, the counterpart of ⌘[, per tab (Z2 D8).
void main() {
  testWidgets('⌘] opens again the page ⌘[ left', (tester) async {
    final c = await pumpTabs(tester);
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    expect(find.byType(SettingsScreen), findsOneWidget);

    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(find.byType(SettingsScreen), findsNothing);
    await press(tester, LogicalKeyboardKey.bracketRight, meta: true);
    expect(find.byType(SettingsScreen), findsOneWidget);
    // Nowhere further: ⌘] does nothing.
    expect(
      activeTabContainer(c).read(forwardHistoryProvider).canGoForward,
      isFalse,
    );
    await press(tester, LogicalKeyboardKey.bracketRight, meta: true);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('⌘] goes back to the section ⌘[ left', (tester) async {
    final c = await pumpTabs(tester);
    DeskSection shown() => activeTabContainer(c).read(selectedSectionProvider);
    await press(tester, LogicalKeyboardKey.digit3, meta: true);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(shown(), DeskSection.dzis);
    await press(tester, LogicalKeyboardKey.bracketRight, meta: true);
    expect(shown(), DeskSection.sprawy);
    // And ⌘[ still knows the way back.
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(shown(), DeskSection.dzis);
  });

  testWidgets('going somewhere new drops forward', (tester) async {
    final c = await pumpTabs(tester);
    final forward = activeTabContainer(c).read(forwardHistoryProvider);
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(forward.canGoForward, isTrue);
    // Another section picked.
    await press(tester, LogicalKeyboardKey.digit2, meta: true);
    expect(forward.canGoForward, isFalse);

    await press(tester, LogicalKeyboardKey.comma, meta: true);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(forward.canGoForward, isTrue);
    // A page opened.
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    expect(forward.canGoForward, isFalse);
  });

  testWidgets('a menu opened on the page below keeps forward', (tester) async {
    final c = await pumpTabs(tester);
    final forward = activeTabContainer(c).read(forwardHistoryProvider);
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(forward.canGoForward, isTrue);
    // A popup on the section's navigator, as a ⋮ menu or a dropdown is
    // (review of Z2, finding 4): not somewhere new.
    showDialog<void>(
      context: tester.element(find.byType(TodayScreen)),
      useRootNavigator: false,
      builder: (_) => const Text('menu'),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('menu'))).pop();
    await tester.pumpAndSettle();
    expect(forward.canGoForward, isTrue);
    await press(tester, LogicalKeyboardKey.bracketRight, meta: true);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('each tab has its own forward', (tester) async {
    final c = await pumpTabs(tester);
    final tabs = c.read(deskTabsProvider);
    await press(tester, LogicalKeyboardKey.comma, meta: true);
    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    final first = tabs.active;
    tabs.open();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.bracketRight, meta: true);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(first.container.read(forwardHistoryProvider).canGoForward, isTrue);

    tabs.activate(0);
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.bracketRight, meta: true);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });
}
