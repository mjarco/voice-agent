import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:voice_agent/core/links/link_opener.dart';
import 'package:voice_agent/core/widgets/agent_markdown_style.dart';
import 'package:voice_agent/features/files/presentation/files_providers.dart';
import 'package:voice_agent/core/providers/mentions_provider.dart';
import 'package:pa_core/core/words/mention_words.dart';

/// A markdown file of the owner's tree, rendered (F7): a relative link opens
/// the file or folder it names through the same routes; an image with a
/// relative address is read from the tree with the app's token. An address
/// outside the tree is never loaded: its image shows its alt text, and its
/// link opens in the browser only on a tap.
class TreeMarkdown extends ConsumerWidget {
  const TreeMarkdown({
    super.key,
    required this.path,
    required this.text,
    required this.onOpenPath,
  });

  /// The file's tree path, which its relative links start from.
  final String path;
  final String text;

  /// Opens a tree path a link names.
  final void Function(String path) onOpenPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MarkdownBody(
      data: text,
      selectable: true,
      softLineBreak: true,
      styleSheet: agentMarkdownStyle(Theme.of(context)),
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
          openMention(context, ref, thing);
          return;
        }
        final target = resolveTreeLink(path, href);
        if (target != null) {
          onOpenPath(target);
          return;
        }
        final uri = Uri.tryParse(href);
        if (uri != null && isOpenableLink(uri)) {
          ref.read(linkOpenerProvider).open(uri);
        }
      },
      imageBuilder: (uri, title, alt) {
        final target = uri.hasScheme ? null : resolveTreeLink(path, '$uri');
        if (target == null || !isImageName(target)) {
          final label = (alt ?? '').trim().isEmpty ? 'zewnętrzny' : alt!.trim();
          return Text(
            '[obraz: $label]',
            style: const TextStyle(fontStyle: FontStyle.italic),
          );
        }
        return TreeImage(path: target, alt: alt);
      },
    );
  }
}

/// An image of the tree, read through PA.
class TreeImage extends ConsumerWidget {
  const TreeImage({super.key, required this.path, this.alt});

  final String path;
  final String? alt;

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
          loading: () => const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          error: (e, _) => missing(
            e is FileNotFoundException ? 'nie ma go' : 'nie wczytano',
          ),
          data: (f) => ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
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
