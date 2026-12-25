import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:voice_agent/features/files/data/file_opener.dart';
import 'package:voice_agent/features/files/data/file_picking.dart';
import 'package:voice_agent/features/files/presentation/files_providers.dart';

/// After a write: every listing and folder is read again.
void filesChanged(WidgetRef ref) {
  ref.invalidate(folderListingProvider);
  ref.invalidate(ownerFolderProvider);
}

void say(BuildContext context, String text) {
  // One message at a time: a new one replaces the one shown and any queued.
  ScaffoldMessenger.maybeOf(context)
    ?..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String _two(int n) => n.toString().padLeft(2, '0');

/// A photo from the camera is named by when it was taken
/// (`Zdjęcie 2026-12-25 09.41.jpg`): the camera's own name is a random one.
String photoName(DateTime t, String picked) {
  final dot = picked.lastIndexOf('.');
  final ext = dot > 0 ? picked.substring(dot).toLowerCase() : '.jpg';
  return 'Zdjęcie ${t.year}-${_two(t.month)}-${_two(t.day)} '
      '${_two(t.hour)}.${_two(t.minute)}$ext';
}

/// Picks files from [source] and uploads them into [target], one at a time;
/// an upload never replaces a file (`name (2).ext`). Says what came in.
Future<void> pickAndUpload(
  BuildContext context,
  WidgetRef ref,
  FilesTarget target,
  UploadSource source,
) async {
  final List<XFile> files;
  try {
    files = await ref.read(filePickingProvider).pick(source);
  } catch (e) {
    if (context.mounted) say(context, 'Nie wybrano pliku: $e');
    return;
  }
  if (files.isEmpty || !context.mounted) return;
  final repo = ref.read(filesRepositoryProvider);
  final done = <String>[];
  final failed = <String>[];
  for (final f in files) {
    final name = source == UploadSource.camera
        ? photoName(ref.read(filesClockProvider)(), f.name)
        : (f.name.trim().isEmpty ? 'plik' : f.name);
    try {
      if (await f.length() > maxUploadBytes) {
        failed.add('$name: za duży (najwyżej 100 MB)');
        continue;
      }
      final w = await writeUnique(repo, target, name, await f.readAsBytes());
      done.add(baseTreeName(w.path));
    } catch (e) {
      failed.add('$name: ${filesErrorText(e)}');
    }
  }
  filesChanged(ref);
  if (!context.mounted) return;
  say(
    context,
    [
      if (done.isNotEmpty) 'Wgrano: ${done.join(', ')}',
      if (failed.isNotEmpty) 'Nie wgrano: ${failed.join('; ')}',
    ].join('\n'),
  );
}

/// Asks a note's name, writes `<name>.md` with its title as the first
/// heading, and returns its tree path (null when cancelled or refused).
Future<String?> newNote(
  BuildContext context,
  WidgetRef ref,
  FilesTarget target,
) async {
  final name = await askFileName(context);
  if (name == null || !context.mounted) return null;
  final note = newNoteOf(name);
  try {
    final w = await writeUnique(
      ref.read(filesRepositoryProvider),
      target,
      note.file,
      utf8.encode(note.body),
    );
    filesChanged(ref);
    return w.path;
  } catch (e) {
    if (context.mounted) say(context, 'Nie utworzono: ${filesErrorText(e)}');
    return null;
  }
}

/// Moves the file at [path] to the bin of `matters`, after asking.
Future<void> deleteFile(
  BuildContext context,
  WidgetRef ref,
  String path,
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
        .delete(path, etag: entry.etag ?? '*');
    filesChanged(ref);
  } catch (e) {
    if (context.mounted) say(context, 'Nie usunięto: ${filesErrorText(e)}');
  }
}

/// Reads the file at [path] and hands it to another app of the phone
/// (a PDF viewer, Sheets, …) through an intent. An edit there stays in the
/// copy: it is not sent back.
Future<void> openInOtherApp(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  say(context, 'Otwieram ${baseTreeName(path)}…');
  try {
    final content = await ref.read(filesRepositoryProvider).read(path);
    final opened = await ref.read(fileOpenerProvider).open(content);
    if (!opened && context.mounted) {
      say(context, 'Żadna aplikacja na telefonie nie otwiera tego pliku.');
    }
  } catch (e) {
    if (context.mounted) say(context, 'Nie otwarto: ${filesErrorText(e)}');
  }
}

/// A name for a new note: no slash, not hidden.
Future<String?> askFileName(BuildContext context) {
  final text = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        final error = text.text.isEmpty ? null : fileNameProblem(text.text);
        void submit() {
          if (fileNameProblem(text.text) == null) {
            Navigator.of(c).pop(text.text.trim());
          }
        }

        return AlertDialog(
          title: const Text('Nowa notatka'),
          content: TextField(
            key: const Key('files-name-field'),
            controller: text,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Nazwa notatki',
              errorText: error,
            ),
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
              onPressed: fileNameProblem(text.text) == null ? submit : null,
              child: const Text('Utwórz'),
            ),
          ],
        );
      },
    ),
  );
}

/// What can be added to a folder: a note, a photo, a picture from the
/// gallery, a file from the files app.
enum FilesAddition { note, camera, gallery, files }

/// The sheet of [FilesAddition]s.
Future<FilesAddition?> askAddition(BuildContext context) =>
    showModalBottomSheet<FilesAddition>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (a, icon, label) in const [
              (FilesAddition.note, Icons.note_add_outlined, 'Nowa notatka'),
              (FilesAddition.camera, Icons.photo_camera_outlined, 'Zdjęcie'),
              (
                FilesAddition.gallery,
                Icons.photo_library_outlined,
                'Z galerii',
              ),
              (FilesAddition.files, Icons.folder_open_outlined, 'Z plików'),
            ])
              ListTile(
                key: Key('files-add-${a.name}'),
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.of(c).pop(a),
              ),
          ],
        ),
      ),
    );
