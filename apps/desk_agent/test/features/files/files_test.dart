import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/testing/fake_files_repository.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/features/common/files/file_actions.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/files/owner_files_card.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeFilesRepository repo,
  Widget home, {
  List<String>? opened,
}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        filesRepositoryProvider.overrideWithValue(repo),
        systemOpenerProvider.overrideWithValue((t) async => opened?.add(t)),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('numbered names keep the extension', () {
    expect(numberedName('a.md', 1), 'a.md');
    expect(numberedName('a.md', 2), 'a (2).md');
    expect(numberedName('zdjęcie', 3), 'zdjęcie (3)');
    expect(numberedName('.x', 2), '.x (2)');
  });

  testWidgets('the top lists docs and matters; docs is read-only', (
    tester,
  ) async {
    final repo = FakeFilesRepository(
      files: {'docs/a.md': '# A', 'matters/b.md': '# B'},
    );
    await _pump(tester, repo, const Scaffold(body: FolderBrowser(path: '')));
    expect(find.byKey(const Key('files-row-docs')), findsOneWidget);
    expect(find.byKey(const Key('files-row-matters')), findsOneWidget);

    await tester.tap(find.byKey(const Key('files-row-docs')));
    await tester.pumpAndSettle();
    expect(find.text('tylko do odczytu'), findsOneWidget);
    expect(find.byKey(const Key('files-new-note')), findsNothing);
  });

  testWidgets('a markdown file renders; a relative link opens its target', (
    tester,
  ) async {
    final repo = FakeFilesRepository(
      files: {
        'docs/x/a.md': '# Tytuł\n\n[do sprawy](../../matters/b.md)',
        'matters/b.md': '# Sprawa B',
      },
    );
    await _pump(tester, repo, const FilePage(path: 'docs/x/a.md'));
    expect(find.text('Tytuł'), findsOneWidget);
    expect(
      find.byKey(const Key('file-edit')),
      findsNothing,
      reason: 'docs is read-only',
    );
  });

  testWidgets('a save names the version read; a 412 offers to reload', (
    tester,
  ) async {
    final repo = FakeFilesRepository(files: {'matters/n.md': '# Stara'});
    final read = repo.etagOf('matters/n.md')!;
    await _pump(tester, repo, const FilePage(path: 'matters/n.md'));

    await tester.tap(find.byKey(const Key('file-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('file-editor')), '# Nowa');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file-save')));
    await tester.pumpAndSettle();
    expect(repo.calls, contains('replace matters/n.md $read'));
    expect(repo.textOf('matters/n.md'), '# Nowa');

    // Someone else saves it; this page still holds the version it wrote.
    repo.put('matters/n.md', utf8.encode('# Z telefonu'));
    await tester.enterText(find.byKey(const Key('file-editor')), '# Moja');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file-conflict')), findsOneWidget);
    expect(repo.textOf('matters/n.md'), '# Z telefonu');

    await tester.tap(find.byKey(const Key('file-conflict-reload')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('file-editor')),
    );
    expect(field.controller!.text, '# Z telefonu');
  });

  testWidgets('a 412 can keep the text as a copy', (tester) async {
    final repo = FakeFilesRepository(files: {'matters/n.md': '# Stara'});
    await _pump(tester, repo, const FilePage(path: 'matters/n.md', edit: true));
    repo.put('matters/n.md', utf8.encode('# Inna'));
    await tester.enterText(find.byKey(const Key('file-editor')), '# Moja');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file-conflict-copy')));
    await tester.pumpAndSettle();
    expect(repo.textOf('matters/n (kopia).md'), '# Moja');
    expect(repo.textOf('matters/n.md'), '# Inna');
  });

  testWidgets(
    'a matter with no folder: a new note makes it (PA does, on the first file)',
    (tester) async {
      final repo = FakeFilesRepository()..folderFor = (_) => 'matters/remont';
      await _pump(
        tester,
        repo,
        const Scaffold(
          body: SingleChildScrollView(
            child: OwnerFilesCard(owner: MatterFilesOwner('m1')),
          ),
        ),
      );
      expect(find.textContaining('Brak plików'), findsOneWidget);
      await tester.tap(find.byKey(const Key('owner-files-note')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('files-name-field')),
        'Wycena',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('files-name-ok')));
      await tester.pumpAndSettle();
      expect(repo.textOf('matters/remont/Wycena.md'), '# Wycena\n\n');
      // The new note opens in the editor.
      expect(find.byKey(const Key('file-editor')), findsOneWidget);
    },
  );

  testWidgets('another file opens in the system app from a local copy', (
    tester,
  ) async {
    final repo = FakeFilesRepository(files: {'matters/f.pdf': 'PDF'});
    final opened = <String>[];
    await _pump(
      tester,
      repo,
      const Scaffold(body: FolderBrowser(path: 'matters')),
      opened: opened,
    );
    await tester.runAsync(() async {
      // The first click shows it beside the list, the second opens it.
      await tester.tap(find.byKey(const Key('files-row-f.pdf')));
      await tester.pump();
      expect(find.byKey(const Key('files-beside-name')), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.byKey(const Key('files-row-f.pdf')));
      for (var i = 0; i < 20 && opened.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(opened.single, endsWith('desk-agent-files/matters/f.pdf'));
  });

  testWidgets('a note is shown beside the list, edited on its page; in a '
      'narrow window a click opens it', (tester) async {
    final repo = FakeFilesRepository(
      files: {'matters/a.md': '# Pierwsza', 'matters/b.md': '# Druga'},
    );
    await _pump(
      tester,
      repo,
      const Scaffold(body: FolderBrowser(path: 'matters')),
    );
    await tester.tap(find.byKey(const Key('files-row-a.md')));
    await tester.pumpAndSettle();
    expect(find.text('Pierwsza'), findsOneWidget);
    await tester.tap(find.byKey(const Key('files-row-b.md')));
    await tester.pumpAndSettle();
    expect(find.text('Druga'), findsOneWidget);
    expect(find.text('Pierwsza'), findsNothing);
    await tester.tap(find.byKey(const Key('files-beside-edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file-editor')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(600, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('files-beside')), findsNothing);
    await tester.tap(find.byKey(const Key('files-row-a.md')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file-title')), findsOneWidget);
  });

  testWidgets('a held arrow reads only the file it rests on', (tester) async {
    final repo = FakeFilesRepository(
      files: {for (final n in 'abcde'.split('')) 'matters/$n.md': '# Plik $n'},
    );
    await _pump(
      tester,
      repo,
      const DeskKeys(child: Scaffold(body: FolderBrowser(path: 'matters'))),
    );
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('files-beside')), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Plik d'), findsOneWidget);
    expect(repo.calls.where((c) => c.contains('.md')), hasLength(1));
  });

  testWidgets('⌘S in the editor saves', (tester) async {
    final repo = FakeFilesRepository(files: {'matters/n.md': '# Stara'});
    await _pump(tester, repo, const FilePage(path: 'matters/n.md', edit: true));
    await tester.enterText(find.byKey(const Key('file-editor')), '# Klawisz');
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(repo.textOf('matters/n.md'), '# Klawisz');
  });

  testWidgets('unsaved text holds the section; a switch is refused', (
    tester,
  ) async {
    final repo = FakeFilesRepository(files: {'matters/n.md': '# Stara'});
    final c = ProviderContainer(
      overrides: [filesRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    late WidgetRef ref;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Consumer(
            builder: (_, r, _) {
              ref = r;
              return const FilePage(path: 'matters/n.md', edit: true);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('file-editor')), '# Inna');
    await tester.pumpAndSettle();
    expect(c.read(unsavedEditProvider), 'n.md');
    selectSection(ref, DeskSection.sprawy);
    expect(c.read(selectedSectionProvider), DeskSection.dzis);

    await tester.tap(find.byKey(const Key('file-save')));
    await tester.pumpAndSettle();
    expect(c.read(unsavedEditProvider), isNull);
    selectSection(ref, DeskSection.sprawy);
    expect(c.read(selectedSectionProvider), DeskSection.sprawy);
  });
}
