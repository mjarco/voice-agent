import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/agenda/agenda_screen.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/main.dart';

import 'keys.dart';

/// A tab that opens with its pages (Z2 D6): kept over a restart, brought
/// back by ⇧⌘T, or opened by ⌘-click.
void main() {
  testWidgets('a tab opens with its section and pages; Back goes down them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const DeskAgentApp()),
    );
    await tester.pumpAndSettle();

    final tabs = c.read(deskTabsProvider);
    tabs.open(
      const ViewSeed(
        section: DeskSection.agenda,
        pages: [SettingsPageRequest()],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(tabs.active.pages, [isA<SettingsPageRequest>()]);

    await press(tester, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(AgendaScreen), findsOneWidget);
    expect(tabs.active.pages, isEmpty);
  });
}
