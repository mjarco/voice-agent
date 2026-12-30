import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/features/common/files/file_actions.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/files/tree_markdown.dart';

/// What a file or a folder holds, beside the list it is chosen in (Z9 D2): a
/// note as formatted text, an image as a picture, a folder as its names. Any
/// other file, and one too large to draw at once, only offers its own app.
/// Not a visit: Ulubione and what was opened last do not count it.
class FilePreview extends ConsumerWidget {
  const FilePreview({super.key, required this.path, required this.entry});

  final String path;
  final FileEntry entry;

  static const maxNoteBytes = 512 * 1024;
  static const maxImageBytes = 20 * 1024 * 1024;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (entry.isDir) return _folder(context, ref);
    if (entry.isMarkdown && entry.size <= maxNoteBytes) {
      return _note(context, ref);
    }
    if (isImageName(entry.name) && entry.size <= maxImageBytes) {
      return Align(
        alignment: Alignment.topLeft,
        child: TreeImage(path: path, maxHeight: double.infinity),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.isMarkdown || isImageName(entry.name)
              ? 'Za duży na podgląd.'
              : 'Tego pliku nie da się tu pokazać.',
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('preview-system'),
          onPressed: () => openInSystemApp(context, ref, path),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: const Text('Otwórz w aplikacji systemu'),
        ),
      ],
    );
  }

  Widget _note(BuildContext context, WidgetRef ref) => ref
      .watch(notePreviewProvider(path))
      .when(
        skipLoadingOnReload: true,
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => _error(e, () {
          ref.invalidate(notePreviewProvider(path));
        }),
        data: (f) {
          final text = utf8.decode(f.bytes, allowMalformed: true);
          return text.trim().isEmpty
              ? const Text('Pusta notatka.')
              : TreeMarkdown(
                  path: path,
                  text: text,
                  onOpenPath: (p) => openTreePath(context, ref, p),
                );
        },
      );

  Widget _folder(BuildContext context, WidgetRef ref) => ref
      .watch(folderListingProvider(path))
      .when(
        skipLoadingOnReload: true,
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => _error(e, () {
          ref.invalidate(folderListingProvider(path));
        }),
        data: (l) => Text(
          l.entries.isEmpty
              ? 'Pusty folder.'
              : [for (final e in l.entries) e.name].join('\n'),
        ),
      );

  Widget _error(Object e, VoidCallback again) => Row(
    children: [
      Expanded(child: Text(filesErrorText(e))),
      IconButton(
        tooltip: 'Spróbuj ponownie',
        icon: const Icon(Icons.refresh),
        onPressed: again,
      ),
    ],
  );
}
