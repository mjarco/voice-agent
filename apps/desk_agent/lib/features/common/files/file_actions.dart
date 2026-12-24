import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/files_provider.dart';

/// Where a new file goes: a folder of the tree, or the folder of a matter or
/// a commitment (made by PA on the first file, ADR-API-146).
sealed class FilesTarget {
  const FilesTarget();

  Future<WrittenFile> write(FilesRepository repo, String name, List<int> b);
}

class FolderTarget extends FilesTarget {
  const FolderTarget(this.path);
  final String path;

  @override
  Future<WrittenFile> write(FilesRepository repo, String name, List<int> b) =>
      repo.create(joinTreePath(path, name), b);
}

class OwnerTarget extends FilesTarget {
  const OwnerTarget(this.owner);
  final FilesOwner owner;

  @override
  Future<WrittenFile> write(FilesRepository repo, String name, List<int> b) =>
      repo.putInto(owner, name, b);
}

/// The most PA takes in one file (ADR-API-145).
const maxUploadBytes = 100 * 1024 * 1024;

/// What a failure of the tree says to the owner.
String filesErrorText(Object e) => switch (e) {
  FileChangedException() => 'Plik zmienił się, odkąd go wczytano.',
  FileExistsException() => 'Taka nazwa już jest w tym folderze.',
  FileReadOnlyException() => 'docs są tylko do odczytu.',
  FileTooLargeException() => 'Plik jest za duży (najwyżej 100 MB).',
  FileNotFoundException() => 'Nie ma takiego pliku ani folderu.',
  FilesException(code: 'proposed') =>
    'Proponowana sprawa nie ma jeszcze folderu: najpierw ją przyjmij.',
  FilesException(:final message) => message,
  _ => '$e',
};

/// After a write: every listing and folder is read again.
void filesChanged(WidgetRef ref) {
  ref.invalidate(folderListingProvider);
  ref.invalidate(ownerFolderProvider);
}

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// [name] with ` (2)`, ` (3)`… before its extension.
String numberedName(String name, int n) {
  if (n <= 1) return name;
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name ($n)';
  return '${name.substring(0, dot)} ($n)${name.substring(dot)}';
}

/// Writes a new file under [name], or `name (2)`… when the name is taken:
/// an upload never replaces a file. The name it landed under is in the
/// result's path.
Future<WrittenFile> writeUnique(
  FilesRepository repo,
  FilesTarget target,
  String name,
  List<int> bytes,
) async {
  for (var n = 1; ; n++) {
    try {
      return await target.write(repo, numberedName(name, n), bytes);
    } on FileExistsException {
      if (n >= 50) rethrow;
    }
  }
}

/// Uploads [files] into [target], one at a time, and says what came in.
Future<void> uploadFiles(
  BuildContext context,
  WidgetRef ref,
  FilesTarget target,
  List<XFile> files,
) async {
  if (files.isEmpty) return;
  final repo = ref.read(filesRepositoryProvider);
  final done = <String>[];
  final failed = <String>[];
  for (final f in files) {
    try {
      if (await f.length() > maxUploadBytes) {
        failed.add('${f.name}: za duży (najwyżej 100 MB)');
        continue;
      }
      final w = await writeUnique(repo, target, f.name, await f.readAsBytes());
      done.add(baseTreeName(w.path));
    } catch (e) {
      failed.add('${f.name}: ${filesErrorText(e)}');
    }
  }
  filesChanged(ref);
  if (!context.mounted) return;
  _say(
    context,
    [
      if (done.isNotEmpty) 'Wgrano: ${done.join(', ')}',
      if (failed.isNotEmpty) 'Nie wgrano: ${failed.join('; ')}',
    ].join('\n'),
  );
}

/// The system's file dialog, then [uploadFiles].
Future<void> pickAndUpload(
  BuildContext context,
  WidgetRef ref,
  FilesTarget target,
) async {
  final files = await openFiles(confirmButtonText: 'Wgraj');
  if (!context.mounted) return;
  await uploadFiles(context, ref, target, files);
}

/// Asks a note's name, writes `<name>.md` with its title as the first
/// heading, and returns its tree path (null when cancelled or refused).
Future<String?> newNote(
  BuildContext context,
  WidgetRef ref,
  FilesTarget target,
) async {
  final name = await askFileName(
    context,
    title: 'Nowa notatka',
    label: 'Nazwa notatki',
    action: 'Utwórz',
  );
  if (name == null || !context.mounted) return null;
  final file = isMarkdownName(name) ? name : '$name.md';
  final title = file.replaceFirst(
    RegExp(r'\.(md|markdown)$', caseSensitive: false),
    '',
  );
  try {
    final w = await writeUnique(
      ref.read(filesRepositoryProvider),
      target,
      file,
      utf8.encode('# $title\n\n'),
    );
    filesChanged(ref);
    return w.path;
  } catch (e) {
    if (context.mounted) _say(context, 'Nie utworzono: ${filesErrorText(e)}');
    return null;
  }
}

/// Asks a folder's name and makes it in [folder].
Future<void> newFolder(
  BuildContext context,
  WidgetRef ref,
  String folder,
) async {
  final name = await askFileName(
    context,
    title: 'Nowy folder',
    label: 'Nazwa folderu',
    action: 'Utwórz',
  );
  if (name == null || !context.mounted) return;
  try {
    await ref.read(filesRepositoryProvider).makeDir(joinTreePath(folder, name));
    filesChanged(ref);
  } catch (e) {
    if (context.mounted) _say(context, 'Nie utworzono: ${filesErrorText(e)}');
  }
}

/// Moves [entry] of [folder] to the bin, after asking.
Future<void> deleteEntry(
  BuildContext context,
  WidgetRef ref,
  String folder,
  FileEntry entry,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(entry.isDir ? 'Usunąć folder?' : 'Usunąć plik?'),
      content: Text(
        '${entry.name}${entry.isDir ? ' razem z zawartością' : ''} trafi do '
        'kosza (matters/.trash), skąd można go wyjąć.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(c).pop(false),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('files-delete-confirm'),
          onPressed: () => Navigator.of(c).pop(true),
          child: const Text('Usuń'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await ref
        .read(filesRepositoryProvider)
        .delete(joinTreePath(folder, entry.name), etag: entry.etag ?? '*');
    filesChanged(ref);
  } catch (e) {
    if (context.mounted) _say(context, 'Nie usunięto: ${filesErrorText(e)}');
  }
}

/// Reads the file at [path], puts a copy in the temporary folder and opens
/// it in the system's own app (Podgląd, Numbers, …). An edit there stays in
/// the copy: it is not sent back.
Future<void> openInSystemApp(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  _say(context, 'Otwieram ${baseTreeName(path)}…');
  try {
    final content = await ref.read(filesRepositoryProvider).read(path);
    final local = await localCopyOf(content);
    await ref.read(systemOpenerProvider)(local.path);
  } catch (e) {
    if (context.mounted) _say(context, 'Nie otwarto: ${filesErrorText(e)}');
  }
}

/// A name for a new file or folder: no slash, not hidden, not `.`/`..`.
Future<String?> askFileName(
  BuildContext context, {
  required String title,
  required String label,
  required String action,
}) {
  final text = TextEditingController();
  String? check(String v) {
    final s = v.trim();
    if (s.isEmpty) return 'Podaj nazwę';
    if (s.contains('/') || s.contains('\\')) return 'Bez ukośnika';
    if (s.startsWith('.')) return 'Nazwa nie może zaczynać się kropką';
    return null;
  }

  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        final error = text.text.isEmpty ? null : check(text.text);
        void submit() {
          if (check(text.text) == null) Navigator.of(c).pop(text.text.trim());
        }

        return AlertDialog(
          title: Text(title),
          content: TextField(
            key: const Key('files-name-field'),
            controller: text,
            autofocus: true,
            decoration: InputDecoration(labelText: label, errorText: error),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: const Text('Anuluj'),
            ),
            FilledButton(
              key: const Key('files-name-ok'),
              onPressed: check(text.text) == null ? submit : null,
              child: Text(action),
            ),
          ],
        );
      },
    ),
  );
}
