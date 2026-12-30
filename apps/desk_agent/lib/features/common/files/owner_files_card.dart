import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/features/common/files/file_actions.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';

/// "Pliki" on a matter's or a commitment's page (F5): what its folder in
/// `matters` holds, a new note, an upload by the dialog or by dragging files
/// onto the card. PA makes the folder (under its parents') on the first file
/// (ADR-API-146); until then the card says there are none.
class OwnerFilesCard extends ConsumerWidget {
  const OwnerFilesCard({super.key, required this.owner, this.onTap});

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
                        for (final (i, e) in f.entries.indexed)
                          FileEntryRow(
                            index: firstKeyIndex + i,
                            folder: f.path!,
                            entry: e,
                            writable: true,
                            onTap: onTap,
                          ),
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
