import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
