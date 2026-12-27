import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/today/today_screen.dart';
import 'package:desk_agent/main.dart';

import 'keys.dart';

/// The tabs of the window (Z2 D4): each the whole view with the rail, over
/// shared data.
Future<ProviderContainer> pumpTabs(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1180, 800);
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

/// A page of the shown tab's section, with a field to type in.
Future<void> openPage(WidgetTester tester, ProviderContainer c, String text) async {
  final nav = currentNavigatorOf(activeTabContainer(c));
  nav!.push(
    deskPageRoute<void>(
      const SettingsPageRequest(),
      (_) => Scaffold(
        body: Column(
          children: [Text(text), TextField(key: Key('field-$text'))],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

NavigatorState? currentNavigatorOf(ProviderContainer tab) => tab
    .read(sectionNavigatorKeysProvider)[tab.read(selectedSectionProvider)]
    ?.currentState;

void main() {
  testWidgets('each tab has its own section and pages; the data is shared', (
    tester,
  ) async {
    final c = await pumpTabs(tester);
    final tabs = c.read(deskTabsProvider);
    final first = tabs.active;
    await openPage(tester, c, 'Strona pierwszej');

    tabs.open();
    await tester.pumpAndSettle();
    final second = tabs.active;
    expect(identical(first, second), isFalse);
    // A new tab is Dziś, fresh: the first tab's page is not shown.
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.text('Strona pierwszej'), findsNothing);

    await press(tester, LogicalKeyboardKey.digit3, meta: true);
    expect(second.section, DeskSection.sprawy);
    expect(first.section, DeskSection.dzis);

    // The data is one: both tabs read the app's client.
    expect(
      identical(
        first.container.read(chatRepositoryProvider),
        second.container.read(chatRepositoryProvider),
      ),
      isTrue,
    );
    // The view is not: each its own navigators.
    expect(
      identical(
        first.container.read(sectionNavigatorKeysProvider),
        second.container.read(sectionNavigatorKeysProvider),
      ),
      isFalse,
    );

    tabs.activate(0);
    await tester.pumpAndSettle();
    expect(find.text('Strona pierwszej'), findsOneWidget);
    expect(first.pages, [isA<SettingsPageRequest>()]);
    expect(second.pages, isEmpty);
  });

  testWidgets('a tab in the background stays alive, its typed text too', (
    tester,
  ) async {
    final c = await pumpTabs(tester);
    final tabs = c.read(deskTabsProvider);
    await openPage(tester, c, 'Pisane');
    await tester.enterText(find.byKey(const Key('field-Pisane')), 'w toku');

    tabs.open();
    await tester.pumpAndSettle();
    // Hidden, not gone: built, but off the screen and with no tickers.
    expect(find.text('Pisane'), findsNothing);
    expect(find.text('Pisane', skipOffstage: false), findsOneWidget);
    final hidden = tester.element(find.text('Pisane', skipOffstage: false));
    expect(TickerMode.valuesOf(hidden).enabled, isFalse);

    tabs.activate(0);
    await tester.pumpAndSettle();
    expect(find.text('w toku'), findsOneWidget);
  });

  testWidgets('a tab is built when first shown', (tester) async {
    final c = await pumpTabs(tester);
    final tabs = c.read(deskTabsProvider);
    final behind = tabs.open(const ViewSeed(section: DeskSection.agenda), false);
    await tester.pumpAndSettle();
    expect(behind.built, isFalse);
    expect(tabs.activeIndex, 0);
    tabs.next();
    await tester.pumpAndSettle();
    expect(behind.built, isTrue);
    expect(tabs.active, same(behind));
  });

  testWidgets('closing a tab shows the next one, else the one before; the '
      'last tab stays', (tester) async {
    final c = await pumpTabs(tester);
    final tabs = c.read(deskTabsProvider);
    final a = tabs.active;
    final b = tabs.open();
    final d = tabs.open();
    await tester.pumpAndSettle();
    expect(tabs.tabs, [a, b, d]);

    tabs.activate(1);
    expect(tabs.close(b), isTrue);
    await tester.pumpAndSettle();
    expect(tabs.active, same(d));
    expect(tabs.close(d), isTrue);
    await tester.pumpAndSettle();
    expect(tabs.active, same(a));
    expect(tabs.close(a), isFalse);
    expect(tabs.tabs, [a]);
  });

  test('next and previous go round', () {
    final root = ProviderContainer();
    addTearDown(root.dispose);
    final tabs = root.read(deskTabsProvider);
    tabs
      ..open()
      ..open();
    expect(tabs.activeIndex, 2);
    tabs.next();
    expect(tabs.activeIndex, 0);
    tabs.previous();
    expect(tabs.activeIndex, 2);
  });

  testWidgets('the tab bar shows with two tabs, named by their pages', (
    tester,
  ) async {
    final c = await pumpTabs(tester);
    final tabs = c.read(deskTabsProvider);
    expect(find.byKey(const Key('desk-tab-bar')), findsNothing);

    currentNavigatorOf(activeTabContainer(c))!.push(
      deskPageRoute<void>(
        const FolderPageRequest('docs/plany'),
        (_) => const Scaffold(body: Text('Folder')),
      ),
    );
    await tester.pumpAndSettle();
    tabs.open();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.digit2, meta: true);

    expect(find.byKey(const Key('desk-tab-bar')), findsOneWidget);
    final bar = find.byKey(const Key('desk-tab-bar'));
    // The first by its folder, the second by its section.
    expect(find.descendant(of: bar, matching: find.text('plany')), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.text('Agenda')), findsOneWidget);

    // A click shows a tab.
    await tester.tap(find.descendant(of: bar, matching: find.text('plany')));
    await tester.pumpAndSettle();
    expect(tabs.activeIndex, 0);
    expect(find.text('Folder'), findsOneWidget);

    // × closes it; with one tab left the bar goes.
    await tester.tap(find.byKey(Key('desk-tab-close-${tabs.active.id}')));
    await tester.pumpAndSettle();
    expect(tabs.tabs, hasLength(1));
    expect(find.byKey(const Key('desk-tab-bar')), findsNothing);
  });

  testWidgets('a tab with an unsaved edit is not closed, and says why', (
    tester,
  ) async {
    final c = await pumpTabs(tester);
    final tabs = c.read(deskTabsProvider);
    final first = tabs.active;
    first.container.read(unsavedEditProvider.notifier).state = 'notatka.md';
    tabs.open();
    await tester.pumpAndSettle();

    expect(tabs.closeAsked(first), isFalse);
    await tester.pump();
    expect(tabs.tabs, hasLength(2));
    expect(find.textContaining('notatka.md'), findsOneWidget);

    first.container.read(unsavedEditProvider.notifier).state = null;
    expect(tabs.closeAsked(first), isTrue);
    await tester.pumpAndSettle();
    expect(tabs.tabs, hasLength(1));
  });
}
