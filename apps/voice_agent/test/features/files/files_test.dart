import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:voice_agent/features/files/data/file_opener.dart';
import 'package:voice_agent/features/files/data/file_picking.dart';
import 'package:voice_agent/features/files/presentation/file_actions.dart';
import 'package:voice_agent/features/files/presentation/file_screens.dart';
import 'package:voice_agent/features/files/presentation/files_providers.dart';
import 'package:voice_agent/features/files/presentation/owner_files_section.dart';

class _Opener implements FileOpener {
  final opened = <FileContent>[];
  bool answer = true;

  @override
  Future<bool> open(FileContent content) async {
    opened.add(content);
    return answer;
  }
}

class _Picking implements FilePicking {
  final picks = <UploadSource, List<XFile>>{};

  @override
  Future<List<XFile>> pick(UploadSource source) async => picks[source] ?? [];
}

const _matter = MatterFilesOwner('m1');

Future<void> _pump(
  WidgetTester tester,
  FakeFilesRepository repo,
  Widget home, {
  _Opener? opener,
  _Picking? picking,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        filesRepositoryProvider.overrideWithValue(repo),
        fileOpenerProvider.overrideWithValue(opener ?? _Opener()),
        filePickingProvider.overrideWithValue(picking ?? _Picking()),
        filesClockProvider.overrideWithValue(
          () => DateTime(2026, 12, 25, 9, 41),
        ),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
}

Widget _section(FilesOwner owner) => Scaffold(
  body: ListView(children: [OwnerFilesSection(owner: owner)]),
);

void main() {
  test('a photo is named by when it was taken', () {
    expect(
      photoName(DateTime(2026, 12, 5, 7, 3), 'scaled_8f2c.JPG'),
      'Zdjęcie 2026-12-05 07.03.jpg',
    );
    expect(
      photoName(DateTime(2026, 1, 1), 'x'),
      'Zdjęcie 2026-01-01 00.00.jpg',
    );
  });

  testWidgets('a matter with no folder gets one from its first note, which '
      'opens in the editor', (tester) async {
    final repo = FakeFilesRepository()..folderFor = (_) => 'matters/kuchnia';
    await _pump(tester, repo, _section(_matter));
    expect(find.textContaining('Brak plików'), findsOneWidget);

    await tester.tap(find.byKey(const Key('owner-files-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('files-add-note')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('files-name-field')), 'Plan');
    await tester.pump();
    await tester.tap(find.byKey(const Key('files-name-ok')));
    await tester.pumpAndSettle();

    expect(repo.textOf('matters/kuchnia/Plan.md'), '# Plan\n\n');
    expect(find.byKey(const Key('file-editor')), findsOneWidget);
  });

  testWidgets('markdown renders with its tree image; docs has no Edytuj', (
    tester,
  ) async {
    final repo = FakeFilesRepository(
      files: {'docs/a.md': '# Tytuł\n\n![szkic](img/s.png)\n\n- [x] zrobione'},
    )..put('docs/img/s.png', base64.decode(_png));
    await _pump(tester, repo, const FileScreen(path: 'docs/a.md'));
    expect(find.text('Tytuł'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outlined), findsOneWidget);
    expect(find.byKey(const Key('file-edit')), findsNothing);
  });

  testWidgets('a save names the version read; a 412 reloads', (tester) async {
    final repo = FakeFilesRepository(files: {'matters/n.md': 'raz'});
    await _pump(tester, repo, const FileScreen(path: 'matters/n.md'));
    await tester.tap(find.byKey(const Key('file-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('file-editor')), 'dwa');
    await tester.pump();
    await tester.tap(find.byKey(const Key('file-save')));
    await tester.pumpAndSettle();
    expect(repo.textOf('matters/n.md'), 'dwa');

    // Another device writes meanwhile.
    repo.put('matters/n.md', utf8.encode('z laptopa'));
    await tester.enterText(find.byKey(const Key('file-editor')), 'trzy');
    await tester.pump();
    await tester.tap(find.byKey(const Key('file-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file-conflict')), findsOneWidget);
    await tester.tap(find.byKey(const Key('file-conflict-reload')));
    await tester.pumpAndSettle();
    expect(repo.textOf('matters/n.md'), 'z laptopa');
    expect(find.text('z laptopa'), findsOneWidget);
  });

  testWidgets('a 412 can keep the text as a copy', (tester) async {
    final repo = FakeFilesRepository(files: {'matters/n.md': 'raz'});
    await _pump(tester, repo, const FileScreen(path: 'matters/n.md'));
    await tester.tap(find.byKey(const Key('file-edit')));
    await tester.pumpAndSettle();
    repo.put('matters/n.md', utf8.encode('z laptopa'));
    await tester.enterText(find.byKey(const Key('file-editor')), 'moje');
    await tester.pump();
    await tester.tap(find.byKey(const Key('file-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('file-conflict-copy')));
    await tester.pumpAndSettle();
    expect(repo.textOf('matters/n (kopia).md'), 'moje');
    expect(repo.textOf('matters/n.md'), 'z laptopa');
  });

  testWidgets('a photo and gallery pictures land in the folder, never over '
      'a file', (tester) async {
    final repo = FakeFilesRepository(
      files: {'matters/m1/Zdjęcie 2026-12-25 09.41.jpg': 'stare'},
    )..ownerFolders[_matter] = 'matters/m1';
    final picking = _Picking()
      ..picks[UploadSource.camera] = [
        XFile.fromData(
          utf8.encode('nowe'),
          path: '/x/scaled_1.jpg',
          name: 'scaled_1.jpg',
        ),
      ]
      ..picks[UploadSource.gallery] = [
        XFile.fromData(utf8.encode('a'), path: '/x/a.png', name: 'a.png'),
        XFile.fromData(utf8.encode('b'), path: '/x/b.pdf', name: 'b.pdf'),
      ];
    await _pump(tester, repo, _section(_matter), picking: picking);

    for (final key in ['files-add-camera', 'files-add-gallery']) {
      await tester.tap(find.byKey(const Key('owner-files-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      // The snackbar of what came in goes before the next pick.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    }
    expect(repo.textOf('matters/m1/Zdjęcie 2026-12-25 09.41.jpg'), 'stare');
    expect(repo.textOf('matters/m1/Zdjęcie 2026-12-25 09.41 (2).jpg'), 'nowe');
    expect(repo.textOf('matters/m1/a.png'), 'a');
    expect(repo.textOf('matters/m1/b.pdf'), 'b');
    expect(find.byKey(const Key('file-entry-b.pdf')), findsOneWidget);
  });

  testWidgets('another file goes to another app; none taking it is said', (
    tester,
  ) async {
    final repo = FakeFilesRepository(files: {'matters/m1/f.pdf': '%PDF'})
      ..ownerFolders[_matter] = 'matters/m1';
    final opener = _Opener();
    await _pump(tester, repo, _section(_matter), opener: opener);
    await tester.tap(find.byKey(const Key('file-entry-f.pdf')));
    await tester.pumpAndSettle();
    expect(opener.opened.single.path, 'matters/m1/f.pdf');

    opener.answer = false;
    await tester.tap(find.byKey(const Key('file-entry-f.pdf')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Żadna aplikacja'), findsOneWidget);
  });

  testWidgets('a long press moves a file to the bin, after asking', (
    tester,
  ) async {
    final repo = FakeFilesRepository(files: {'matters/m1/x.txt': 'x'})
      ..ownerFolders[_matter] = 'matters/m1';
    await _pump(tester, repo, _section(_matter));
    await tester.longPress(find.byKey(const Key('file-entry-x.txt')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('files-delete-confirm')));
    await tester.pumpAndSettle();
    expect(repo.textOf('matters/m1/x.txt'), isNull);
    expect(find.textContaining('Brak plików'), findsOneWidget);
  });

  test('the copy for another app keeps the tree path and the type', () async {
    final dir = await Directory.systemTemp.createTemp('va-files');
    addTearDown(() => dir.delete(recursive: true));
    final c = FileContent(
      path: 'matters/m1/../f.pdf',
      bytes: Uint8List.fromList([1, 2]),
      contentType: 'application/pdf; charset=binary',
      etag: '"1"',
    );
    final f = await localCopyOf(c, cache: dir);
    expect(f.path, '${dir.path}/tree-files/matters/m1/f.pdf');
    expect(await f.readAsBytes(), [1, 2]);
    expect(mimeOf(c), 'application/pdf');
  });
}

/// A 1×1 PNG.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
