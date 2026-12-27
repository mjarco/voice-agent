import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/core/tabs/saved_tabs.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/features/today/today_screen.dart';
import 'package:desk_agent/main.dart';

class _MemoryStore implements TabsStore {
  final List<SavedTabs> written = [];

  @override
  Future<void> write(SavedTabs tabs) async => written.add(tabs);
}

Future<ProviderContainer> _start(
  WidgetTester tester, {
  SavedTabs? saved,
  TabsStore? store,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(1180, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = ProviderContainer(
    overrides: [
      savedTabsProvider.overrideWithValue(saved),
      tabsStoreProvider.overrideWithValue(store),
      ...overrides,
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: c, child: const DeskAgentApp()),
  );
  await tester.pumpAndSettle();
  return c;
}

/// The tabs outlive a restart (Z2 D9).
void main() {
  testWidgets('the window opens with the tabs kept, the kept one shown', (
    tester,
  ) async {
    final c = await _start(
      tester,
      saved: const SavedTabs(
        tabs: [
          ViewSeed(),
          ViewSeed(
            section: DeskSection.agenda,
            pages: [SettingsPageRequest()],
            back: [DeskSection.dzis],
          ),
        ],
        active: 1,
        closed: [ViewSeed(section: DeskSection.zakupy)],
      ),
    );
    final tabs = c.read(deskTabsProvider);
    expect(tabs.tabs, hasLength(2));
    expect(tabs.activeIndex, 1);
    expect(find.byKey(const Key('desk-tab-bar')), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(tabs.active.section, DeskSection.agenda);
    expect(tabs.active.pages, [isA<SettingsPageRequest>()]);
    expect(tabs.closed.single.section, DeskSection.zakupy);

    tabs.activate(0);
    await tester.pumpAndSettle();
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets('a change is written once, after a moment; a tab not shown '
      'since the start keeps its pages', (tester) async {
    final store = _MemoryStore();
    final c = await _start(
      tester,
      store: store,
      saved: const SavedTabs(
        tabs: [
          ViewSeed(),
          ViewSeed(section: DeskSection.agenda, pages: [SettingsPageRequest()]),
        ],
      ),
    );
    final tabs = c.read(deskTabsProvider);
    expect(store.written, isEmpty);
    tabs.open(const ViewSeed(section: DeskSection.zakupy));
    await tester.pumpAndSettle();
    expect(store.written, isEmpty);
    await tester.pump(DeskTabs.keepDelay);
    expect(store.written, hasLength(1));
    final kept = store.written.single;
    expect(kept.tabs.map((t) => t.section), [
      DeskSection.dzis,
      DeskSection.zakupy,
      DeskSection.agenda,
    ]);
    expect(kept.active, 1);
    // The Agenda tab was never shown: its page is still kept.
    expect(kept.tabs.last.pages, [isA<SettingsPageRequest>()]);
  });

  testWidgets('a kept page whose thing is gone leaves for the section', (
    tester,
  ) async {
    final files = FakeFilesRepository(files: {'docs/a.md': '# A'});
    final c = await _start(
      tester,
      overrides: [
        mattersRepositoryProvider.overrideWithValue(FakeMattersRepository()),
        filesRepositoryProvider.overrideWithValue(files),
      ],
      saved: const SavedTabs(
        tabs: [
          ViewSeed(
            section: DeskSection.sprawy,
            pages: [MatterPageRequest('gone')],
          ),
          ViewSeed(
            section: DeskSection.pliki,
            pages: [FolderPageRequest('docs'), FilePageRequest('docs/b.md')],
          ),
          ViewSeed(
            section: DeskSection.pliki,
            pages: [FolderPageRequest('docs'), FilePageRequest('docs/a.md')],
          ),
        ],
      ),
    );
    final tabs = c.read(deskTabsProvider);
    await tester.pumpAndSettle();
    expect(find.text('Nie ma już tej sprawy.'), findsOneWidget);
    expect(tabs.active.pages, isEmpty);

    // Only the page whose thing is gone leaves; its folder stays (review of
    // Z2, finding 1).
    tabs.activate(1);
    await tester.pumpAndSettle();
    expect(find.text('Nie ma już tego pliku.'), findsOneWidget);
    expect(tabs.active.pages.single, isA<FolderPageRequest>());

    // What is still there stays.
    tabs.activate(2);
    await tester.pumpAndSettle();
    expect(find.byType(FilePage), findsOneWidget);
    expect(tabs.active.pages, hasLength(2));
  });

  testWidgets('a kept mini matter deleted from its page leaves its parent '
      'page there, with no word of a thing gone', (tester) async {
    MatterSummary m(String id, String title) =>
        MatterSummary.fromMap({'id': id, 'title': title, 'status': 'active'});
    final p = m('p', 'Parent'), ch = m('c', 'Child');
    final repo = FakeMattersRepository(
      matters: [p, ch],
      details: {
        'p': MatterDetail(matter: p),
        'c': MatterDetail(matter: ch),
      },
    );
    final c = await _start(
      tester,
      overrides: [mattersRepositoryProvider.overrideWithValue(repo)],
      saved: const SavedTabs(
        tabs: [
          ViewSeed(
            section: DeskSection.sprawy,
            pages: [MatterPageRequest('p'), MatterPageRequest('c')],
          ),
        ],
      ),
    );
    final tabs = c.read(deskTabsProvider);
    expect(tabs.active.pages, hasLength(2));
    await tester.tap(find.byKey(const Key('matter-delete')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('matter-confirm')));
    await tester.pumpAndSettle();
    expect(repo.calls, ['delete c']);
    expect((tabs.active.pages.single as MatterPageRequest).matterId, 'p');
    expect(find.byType(MatterPage), findsOneWidget);
    expect(find.text('Nie ma już tej sprawy.'), findsNothing);
  });
}
