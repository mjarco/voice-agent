import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/navigation.dart' show ViewSeed;
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/file_favourites.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/files/favourites_panel.dart';
import 'package:desk_agent/main.dart';

import '../../app/keys.dart';

class _Tokens implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

/// Ulubione beside Pliki (F10): the star and ⌘D save a path, the panel lists
/// them by the last visit and opens them.
Future<ProviderContainer> _pumpApp(
  WidgetTester tester,
  FakeFilesRepository repo, {
  Size size = const Size(1400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    'pa_api_base_url': 'http://host:8898/api/v1',
  });
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: _Tokens(),
  );
  final container = ProviderContainer(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      filesRepositoryProvider.overrideWithValue(repo),
      // The window opens with one tab on Pliki.
      deskTabsProvider.overrideWith(
        (ref) => DeskTabs(
          ref.container,
          tabs: const [ViewSeed(section: DeskSection.pliki)],
        ),
      ),
      // An address is set, so the change stream would connect for real; the
      // test reads no stream (ADR-API-161).
      paChangesListenerProvider.overrideWithValue(
        PaChangesListener(sse: SseClient(apiClient: ApiClient())),
      ),
    ],
  );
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

List<String> _panel(WidgetTester tester) => [
  for (final e in tester.widgetList<ListTile>(
    find.descendant(
      of: find.byKey(const Key('favourites-list')),
      matching: find.byType(ListTile),
    ),
  ))
    (e.key! as ValueKey<String>).value.substring('favourite-'.length),
];

void main() {
  testWidgets(
    'the star and ⌘D save; the panel opens them, newest visit first',
    (tester) async {
      final repo = FakeFilesRepository(
        files: {'matters/dieta/dania.md': '# Dania', 'docs/plan.md': '# Plan'},
      );
      final container = await _pumpApp(tester, repo);
      expect(find.byType(FavouritesPanel), findsOneWidget);
      expect(find.byKey(const Key('favourites-empty')), findsOneWidget);

      // The star of a folder.
      await tester.tap(find.byKey(const Key('files-row-matters')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('files-row-dieta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('files-favourite')));
      await tester.pumpAndSettle();
      expect(_panel(tester), ['matters/dieta']);

      // ⌘D on a file, opened by a second click.
      await tester.tap(find.byKey(const Key('files-row-dania.md')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('files-row-dania.md')));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyD, meta: true);
      expect(_panel(tester), ['matters/dieta/dania.md', 'matters/dieta']);
      final star = tester.widget<IconButton>(
        find.byKey(const Key('files-favourite')),
      );
      expect(star.isSelected, isTrue);

      // The panel stays beside the pages; a row opens its folder, which is
      // now the most recent visit.
      await tester.tap(find.byKey(const Key('favourite-matters/dieta')));
      await tester.pumpAndSettle();
      expect(find.byType(FolderPage), findsWidgets);
      expect(
        tester.widget<SelectableText>(find.byKey(const Key('files-path'))).data,
        '/matters/dieta',
      );
      expect(_panel(tester), ['matters/dieta', 'matters/dieta/dania.md']);

      // ⌘D again takes the folder out; the cross of a row too.
      await press(tester, LogicalKeyboardKey.keyD, meta: true);
      expect(_panel(tester), ['matters/dieta/dania.md']);
      await tester.tap(
        find.byKey(const Key('favourite-remove-matters/dieta/dania.md')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('favourites-empty')), findsOneWidget);
      expect(container.read(fileFavouritesProvider), isEmpty);
    },
  );

  testWidgets(
    '⌘K finds a favourite from another section and opens it in Pliki',
    (tester) async {
      final repo = FakeFilesRepository(
        files: {'matters/dieta/dania.md': '# D'},
      );
      final container = await _pumpApp(tester, repo);
      container
          .read(fileFavouritesProvider.notifier)
          .toggle('matters/dieta/dania.md', isDir: false);
      activeTabContainer(container).read(selectedSectionProvider.notifier).state =
          DeskSection.agenda;
      await tester.pumpAndSettle();
      expect(find.byType(FavouritesPanel), findsNothing);

      await press(tester, LogicalKeyboardKey.keyK, meta: true);
      await tester.enterText(
        find.byKey(const Key('command-palette-field')),
        'dania',
      );
      await tester.pumpAndSettle();
      expect(find.text('Ulubione'), findsWidgets);
      await press(tester, LogicalKeyboardKey.enter);
      expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.pliki);
      expect(find.byType(FavouritesPanel), findsOneWidget);
      expect(find.byKey(const Key('file-title')), findsOneWidget);
    },
  );

  test('the columns of ⌘/ split by height, a group stays whole', () {
    expect(shortcutColumns([]), 0);
    expect(shortcutColumns([5]), 1);
    expect(shortcutColumns([5, 5]), 1);
    expect(shortcutColumns([10, 2, 2, 2, 2, 2]), 1);
    expect(shortcutColumns([3, 3, 3, 3]), 2);
    expect(shortcutColumns([11, 11, 9, 11, 3, 5, 5]), 3);
  });

  testWidgets('⌘/ shows two columns in a wide window, one in a narrow', (
    tester,
  ) async {
    final repo = FakeFilesRepository();
    await _pumpApp(tester, repo);
    await press(tester, LogicalKeyboardKey.slash, meta: true);
    expect(find.byKey(const Key('shortcut-column-1')), findsOneWidget);
    expect(find.byKey(const Key('shortcut-column-2')), findsOneWidget);
    // ⌘D is listed, under the view's own keys too.
    expect(
      find.text('Ulubione: zapisz albo usuń folder, plik'),
      findsOneWidget,
    );
    await press(tester, LogicalKeyboardKey.escape);

    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.slash, meta: true);
    expect(find.byKey(const Key('shortcut-column-2')), findsNothing);
  });
}
