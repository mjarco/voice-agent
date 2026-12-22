import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/menu_bar/window_mode.dart';
import 'package:desk_agent/features/menu_bar/menu_bar_popover.dart';
import 'package:desk_agent/main.dart';

void main() {
  testWidgets('shell shows the sections and switches on tap', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: DeskAgentApp()));

    // Every section label appears in the rail; Dziś is the default selection.
    for (final s in DeskSection.values) {
      expect(find.text(s.label), findsWidgets);
    }
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      DeskSection.dzis.index,
    );

    // Tapping a section in the rail moves the selection to it.
    await tester.tap(find.text('Miejsca').first);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      DeskSection.miejsca.index,
    );
  });

  testWidgets('a page opened in the full window stays out of the popover',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ));

    // A page pushed from inside the shell (as a thread or a routine is).
    final railContext = tester.element(find.byType(NavigationRail));
    Navigator.of(railContext).push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(
        body: Column(children: [
          Text('Strona w pełnym oknie'),
          TextField(autofocus: true),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Strona w pełnym oknie'), findsOneWidget);

    // The tray switches the window to the popover: the popover shows, not
    // the page (A15 D6).
    container.read(windowModeProvider.notifier).state = DeskWindowMode.popover;
    await tester.pumpAndSettle();
    expect(find.byType(MenuBarPopover), findsOneWidget);
    expect(find.text('Strona w pełnym oknie'), findsNothing);

    // The popover's field has the cursor, though the hidden shell's page
    // had it before (A15 D7).
    await tester.pump();
    final field = tester.widget<TextField>(find.descendant(
        of: find.byType(MenuBarPopover), matching: find.byType(TextField)));
    expect(field.focusNode!.hasFocus, isTrue);

    // Back in the full window, the page is where the owner left it.
    container.read(windowModeProvider.notifier).state = DeskWindowMode.full;
    await tester.pumpAndSettle();
    expect(find.text('Strona w pełnym oknie'), findsOneWidget);
    expect(find.byType(MenuBarPopover), findsNothing);
  });
}
