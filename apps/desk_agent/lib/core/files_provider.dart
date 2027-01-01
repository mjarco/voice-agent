import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/data/api_files_repository.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/api_client_provider.dart';

/// The owner's file tree in personal-agent (F5, ADR-API-144/145/146): `docs`
/// and `matters` side by side, and the folder of a matter or a commitment.
/// In core: the Files section, a matter's page and a commitment's page all
/// show it, and features do not import each other.
final filesRepositoryProvider = Provider<FilesRepository>(
  (ref) => ApiFilesRepository(ref.watch(apiClientProvider)),
);

/// A folder of the tree; `''` is the top with its two roots.
final folderListingProvider = FutureProvider.autoDispose
    .family<FolderListing, String>(
      (ref, path) {
        watchAreas(ref, [PaArea.files]);
        return ref.watch(filesRepositoryProvider).list(path);
      },
    );

/// A file of `matters` found by [matterFilesProvider].
typedef TreeFile = ({String path, FileEntry entry});

/// Every file of `matters`, for finding one by name (Z16): the folders are
/// read one level after another, as personal-agent lists one at a time. Kept
/// until a file changes. A folder that cannot be read is left out, unless it
/// is the top one.
final matterFilesProvider = FutureProvider<List<TreeFile>>((ref) async {
  watchAreas(ref, [PaArea.files]);
  final repo = ref.watch(filesRepositoryProvider);
  final files = <TreeFile>[];
  var level = ['matters'];
  // No tree is that deep: a loop of links would be.
  for (var depth = 0; level.isNotEmpty && depth < 12; depth++) {
    final next = <String>[];
    for (var i = 0; i < level.length; i += _listedAtOnce) {
      await Future.wait([
        for (final folder in level.skip(i).take(_listedAtOnce))
          () async {
            final FolderListing l;
            try {
              l = await repo.list(folder);
            } on Exception {
              if (depth == 0) rethrow;
              return;
            }
            for (final e in l.entries) {
              final path = joinTreePath(folder, e.name);
              e.isDir ? next.add(path) : files.add((path: path, entry: e));
            }
          }(),
      ]);
    }
    level = next;
  }
  return files;
});

const _listedAtOnce = 6;

/// The folder of a matter or a commitment (path null while it has none).
final ownerFolderProvider = FutureProvider.autoDispose
    .family<OwnerFolder, FilesOwner>(
      (ref, owner) {
        watchAreas(ref, [PaArea.files]);
        return ref.watch(filesRepositoryProvider).folderOf(owner);
      },
    );

/// A file's bytes, for an image in a markdown file and a preview beside a
/// list (Z9): read again when a file changes anywhere.
final fileContentProvider = FutureProvider.autoDispose
    .family<FileContent, String>((ref, path) {
      watchAreas(ref, [PaArea.files]);
      return ref.watch(filesRepositoryProvider).read(path);
    });

/// Hands a local file or an address to the system's own app: `open` on
/// macOS, `xdg-open` on Linux. Replaced in tests.
typedef SystemOpener = Future<void> Function(String target);

final systemOpenerProvider = Provider<SystemOpener>((ref) => _systemOpen);

Future<void> _systemOpen(String target) async {
  final tool = Platform.isMacOS ? 'open' : 'xdg-open';
  final r = await Process.run(tool, [target]);
  if (r.exitCode != 0) {
    throw ProcessException(tool, [target], '${r.stderr}'.trim(), r.exitCode);
  }
}

/// Where a file of the tree is put to be opened in another app: under the
/// system's temporary folder (not ~/Documents, which asks for access on
/// macOS), at its tree path, so two files of one name do not meet.
Future<File> localCopyOf(FileContent content) async {
  final safe = content.path
      .split('/')
      .where((s) => s.isNotEmpty && s != '.' && s != '..')
      .join(Platform.pathSeparator);
  final file = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}desk-agent-files'
    '${Platform.pathSeparator}$safe',
  );
  await file.parent.create(recursive: true);
  await file.writeAsBytes(content.bytes, flush: true);
  return file;
}
