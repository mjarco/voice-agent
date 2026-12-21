import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/main.dart';

void main() {
  testWidgets('shell shows the sections and switches on tap', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: DeskAgentApp()));

    // Every section label appears in the rail; Dziś is the default body.
    for (final s in DeskSection.values) {
      expect(find.text(s.label), findsWidgets);
    }
    expect(find.text('Dziś'), findsWidgets);

    // Tapping Agenda in the rail changes the body heading.
    await tester.tap(find.text('Agenda').first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(SectionPlaceholder),
        matching: find.text('Agenda'),
      ),
      findsOneWidget,
    );
  });
}
