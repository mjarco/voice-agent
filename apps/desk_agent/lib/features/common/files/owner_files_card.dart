import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/files/file_actions.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/files/file_preview.dart';
import 'package:desk_agent/features/common/files/preview_card.dart';
import 'package:desk_agent/features/common/row_clicks.dart';
import 'package:desk_agent/features/common/signals.dart';

/// "Pliki" on a matter's or a commitment's page (F5): what its folder in
/// `matters` holds, a new note, an upload by the dialog or by dragging files
/// onto the card. PA makes the folder (under its parents') on the first file
/// (ADR-API-146); until then the card says there are none.
class OwnerFilesCard extends ConsumerWidget {
  const OwnerFilesCard({
    super.key,
    required this.owner,
    this.onTap,
    this.titles = const {},
  });

  /// The titles of the tasks and the mini matters by their ids: their folders
  /// go by them, not by the names made of an older title.
  final Map<String, String> titles;

  final FilesOwner owner;

  /// [FileEntryRow.onTap] of its rows.
  final void Function(String path, VoidCallback open)? onTap;

  /// The rows' first place in the page's key list.
  static const firstKeyIndex = 1000;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final folder = ref.watch(ownerFolderProvider(owner));
    final target = OwnerTarget(owner);
    final path = folder.valueOrNull?.path;
    Future<void> note() async {
      final p = await newNote(context, ref, target);
      if (p != null && context.mounted) openFile(context, ref, p, edit: true);
    }

    return FilesDropZone(
      target: target,
      child: Card(
        key: const Key('owner-files'),
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Pliki', style: theme.textTheme.titleMedium),
                    ),
                    if (path != null)
                      IconButton(
                        key: const Key('owner-files-folder'),
                        tooltip: 'Otwórz folder',
                        icon: const Icon(Icons.folder_open_outlined),
                        onPressed: () =>
                            openTreePath(context, ref, path, isDir: true),
                      ),
                    TextButton.icon(
                      key: const Key('owner-files-note'),
                      onPressed: note,
                      icon: const Icon(Icons.note_add_outlined, size: 18),
                      label: const Text('Notatka'),
                    ),
                    TextButton.icon(
                      key: const Key('owner-files-upload'),
                      onPressed: () => pickAndUpload(context, ref, target),
                      icon: const Icon(Icons.upload_file_outlined, size: 18),
                      label: const Text('Wgraj…'),
                    ),
                  ],
                ),
              ),
              ...folder.when(
                // Keeps what it shows while it reads again (a change notice, ⌘R).
                skipLoadingOnReload: true,
                loading: () => [
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: LinearProgressIndicator(),
                  ),
                ],
                error: (e, _) => [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.cloud_off),
                    title: Text(filesErrorText(e)),
                    trailing: IconButton(
                      tooltip: 'Spróbuj ponownie',
                      icon: const Icon(Icons.refresh),
                      onPressed: () =>
                          ref.invalidate(ownerFolderProvider(owner)),
                    ),
                  ),
                ],
                data: (f) => f.entries.isEmpty
                    ? [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: Text(
                            'Brak plików. Przeciągnij je tutaj albo dodaj notatkę.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ]
                    : [
                        ..._tree(
                          context,
                          ref,
                          f.path!,
                          f.entries,
                          0,
                          [firstKeyIndex],
                        ),
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// What [folder] holds, and under each folder opened what that one holds
  /// (Z16; the owner's "zróbmy tam drzewo plików"): the folders of a matter's
  /// tasks and mini matters stand in the matter's. [next] is the next free
  /// place in the key list.
  List<Widget> _tree(
    BuildContext context,
    WidgetRef ref,
    String folder,
    List<FileEntry> entries,
    int depth,
    List<int> next,
  ) {
    final rows = <Widget>[];
    for (final e in entries) {
      final path = joinTreePath(folder, e.name);
      final fold = foldOpenProvider('files:$path');
      final open = e.isDir && ref.watch(fold);
      rows.add(
        FileEntryRow(
          key: ValueKey('tree-$path'),
          index: next[0]++,
          folder: folder,
          entry: e,
          writable: true,
          title: titles[e.anchor?.id],
          depth: depth,
          open: open,
          onToggle: e.isDir
              ? () => ref.read(fold.notifier).state = !open
              : null,
          onTap: onTap,
        ),
      );
      if (!open) continue;
      final inside = ref.watch(folderListingProvider(path));
      Widget line(String text, {Widget? button}) => Padding(
        key: ValueKey('tree-line-$path'),
        padding: EdgeInsets.fromLTRB(16 + 24.0 * (depth + 1), 4, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodySmall),
            ),
            ?button,
          ],
        ),
      );
      if (inside.valueOrNull case final l?) {
        l.entries.isEmpty
            ? rows.add(line('Pusty folder.'))
            : rows.addAll(
                _tree(context, ref, path, l.entries, depth + 1, next),
              );
      } else if (inside.hasError) {
        rows.add(
          line(
            filesErrorText(inside.error!),
            button: IconButton(
              tooltip: 'Spróbuj ponownie',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(folderListingProvider(path)),
            ),
          ),
        );
      } else {
        rows.add(line('Wczytuję…'));
      }
    }
    return rows;
  }
}

/// The file or the folder at [path] in the tree of [owner]'s card; null when
/// it is not there or not read yet. [watch] in a build.
FileEntry? ownerFileAt(
  WidgetRef ref,
  FilesOwner owner,
  String path, {
  bool watch = false,
}) {
  final own = ownerFolderProvider(owner);
  final f = (watch ? ref.watch(own) : ref.read(own)).valueOrNull;
  final folder = f?.path;
  if (f == null || folder == null || !path.startsWith('$folder/')) return null;
  final parent = parentTreePath(path);
  var entries = f.entries;
  if (parent != folder) {
    final inside = folderListingProvider(parent);
    entries =
        (watch ? ref.watch(inside) : ref.read(inside)).valueOrNull?.entries ??
        const [];
  }
  final name = baseTreeName(path);
  return entries.where((e) => e.name == name).firstOrNull;
}

/// "Pliki" of a task's page with the file chosen shown under them (Z16; the
/// owner's "podgląd plików w widoku zadania"): ↑ ↓ or a click shows it, Enter
/// or a second click opens it.
class OwnerFilesWithPreview extends ConsumerStatefulWidget {
  const OwnerFilesWithPreview({super.key, required this.owner});

  final FilesOwner owner;

  @override
  ConsumerState<OwnerFilesWithPreview> createState() =>
      _OwnerFilesWithPreviewState();
}

class _OwnerFilesWithPreviewState extends ConsumerState<OwnerFilesWithPreview> {
  final _clicks = RowClicks();

  /// The path shown; it stays while the cursor goes on elsewhere.
  String? _shown;

  void _tap(String path, VoidCallback open) {
    if (_clicks.opens(path)) return open();
    WindowKeys.take(context);
    KeyListScope.maybeOf(context)?.select(path);
    setState(() => _shown = path);
  }

  void _close() {
    KeyListScope.maybeOf(context)?.clearCursor();
    setState(() => _shown = null);
  }

  @override
  Widget build(BuildContext context) {
    final cursor = KeyListScope.maybeOf(context)?.cursorId;
    if (cursor != null && ownerFileAt(ref, widget.owner, cursor) != null) {
      _shown = cursor;
    }
    final path = _shown;
    final entry = path == null
        ? null
        : ownerFileAt(ref, widget.owner, path, watch: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OwnerFilesCard(owner: widget.owner, onTap: _tap),
        if (path != null && entry != null)
          filePreviewCard(
            context,
            ref,
            name: 'task.preview',
            path: path,
            entry: entry,
            onClose: _close,
          ),
      ],
    );
  }
}

/// The preview of the file or the folder at [path] in a [PreviewCard].
Widget filePreviewCard(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required String path,
  required FileEntry entry,
  required VoidCallback onClose,
}) => PreviewCard(
  id: path,
  name: name,
  title: Text(
    entry.name,
    key: const Key('matter-preview-title'),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.titleMedium,
  ),
  onOpen: () => openTreePath(context, ref, path, isDir: entry.isDir),
  onClose: onClose,
  child: FilePreview(
    path: path,
    entry: entry,
    imageHeight: PreviewCard.heightOf(ref, name) - PreviewCard.frame,
  ),
);
