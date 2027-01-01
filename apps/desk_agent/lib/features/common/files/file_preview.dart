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
  const FilePreview({
    super.key,
    required this.path,
    required this.entry,
    required this.imageHeight,
    this.whole = false,
    this.onOpenPath,
  });

  /// Where a link of the note goes; null: to the page of what it names.
  final void Function(String path)? onOpenPath;

  final String path;
  final FileEntry entry;

  /// The room for an image, so all of it is seen at once.
  final double imageHeight;

  /// The whole note, not its start: where it is read (beside the journal).
  final bool whole;

  static const maxNoteBytes = 2 * 1024 * 1024;

  /// How much of a note is drawn: the whole text is laid out at once, and ↓
  /// walks through every note on its way.
  static const maxNoteChars = 12000;
  static const maxWholeChars = 200000;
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
        child: TreeImage(path: path, maxHeight: imageHeight),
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
      .watch(fileContentProvider(path))
      .when(
        skipLoadingOnReload: true,
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => _error(e, () {
          ref.invalidate(fileContentProvider(path));
        }),
        data: (f) {
          final text = utf8.decode(f.bytes, allowMalformed: true);
          if (text.trim().isEmpty) return const Text('Pusta notatka.');
          final start = whole && text.length <= maxWholeChars
              ? text
              : _startOf(text);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TreeMarkdown(
                path: path,
                text: start,
                selectable: false,
                onOpenPath:
                    onOpenPath ?? (p) => openTreePath(context, ref, p),
              ),
              if (start.length < text.length)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'To początek notatki. Całość po otwarciu.',
                    key: const Key('preview-cut'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          );
        },
      );

  /// The first [maxNoteChars] of [text], to the end of a line.
  static String _startOf(String text) {
    if (text.length <= maxNoteChars) return text;
    final line = text.lastIndexOf('\n', maxNoteChars);
    return text.substring(0, line > 0 ? line : maxNoteChars);
  }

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
