import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/core/words/mention_words.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';
import 'package:desk_agent/features/common/message_text.dart';

/// A markdown file of the owner's tree, rendered (F5): a relative link opens
/// the file or folder it names through the same routes (a link from a draft
/// in docs reaches matters, as in the workspace); an image with a relative
/// address is read from the tree with the app's token. An address outside the
/// tree is never loaded: its image shows its alt text (A24 D10), and its link
/// opens in the browser only on a click.
class TreeMarkdown extends ConsumerWidget {
  const TreeMarkdown({
    super.key,
    required this.path,
    required this.text,
    required this.onOpenPath,
    this.selectable = true,
  });

  /// Off where the page's selection does it (a preview): a click into the
  /// text then leaves ↑ ↓ and Enter to the list.
  final bool selectable;

  /// The file's tree path, which its relative links start from.
  final String path;
  final String text;

  /// Opens a tree path a link names.
  final void Function(String path) onOpenPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return MarkdownBody(
      data: text,
      selectable: selectable,
      softLineBreak: true,
      styleSheet: MarkdownStyleSheet.fromTheme(theme),
      // A task item as a box, read-only here (it is edited as text).
      checkboxBuilder: (done) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Icon(
          done ? Icons.check_box_outlined : Icons.check_box_outline_blank,
          size: 18,
        ),
      ),
      onTapLink: (_, href, _) {
        if (href == null) return;
        if (mentionOfHref(href) case final thing?) {
          openMention(ref, thing);
          return;
        }
        final target = resolveTreeLink(path, href);
        if (target != null) {
          onOpenPath(target);
          return;
        }
        final uri = Uri.tryParse(href);
        if (uri != null &&
            const ['http', 'https', 'mailto'].contains(uri.scheme)) {
          ref.read(systemOpenerProvider)(uri.toString());
        }
      },
      imageBuilder: (uri, title, alt) {
        final target = uri.hasScheme ? null : resolveTreeLink(path, '$uri');
        if (target == null || !isImageName(target)) {
          return inertMarkdownImage(uri, title, alt);
        }
        return TreeImage(path: target, alt: alt);
      },
    );
  }
}

/// An image of the tree, read through PA.
class TreeImage extends ConsumerWidget {
  const TreeImage({
    super.key,
    required this.path,
    this.alt,
    this.maxHeight = 480,
  });

  final String path;
  final String? alt;
  final double maxHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = (alt ?? '').trim().isEmpty ? baseTreeName(path) : alt!.trim();
    Widget missing(String why) => Text(
      '[obraz: $label — $why]',
      style: const TextStyle(fontStyle: FontStyle.italic),
    );
    return ref
        .watch(fileContentProvider(path))
        .when(
          // Keeps what it shows while it reads again (a change notice, ⌘R).
          skipLoadingOnReload: true,
          loading: () => const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          error: (e, _) => missing(
            e is FileNotFoundException ? 'nie ma go' : 'nie wczytano',
          ),
          data: (f) => ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Image.memory(
              f.bytes,
              fit: BoxFit.contain,
              semanticLabel: label,
              errorBuilder: (_, _, _) => missing('nieczytelny'),
            ),
          ),
        );
  }
}
