import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

/// The text of one message in a conversation (A18 D2): the owner's as plain
/// text, the agent's rendered as markdown, as on the phone
/// (`apps/voice_agent/lib/features/chat/presentation/thread_screen.dart`).
/// It does not select by itself: the bubble wraps it in a [SelectionArea], so
/// the mouse selects across the paragraphs, lists and code of one answer, and
/// ⌘C or the context menu copies the selection.
class MessageText extends StatelessWidget {
  const MessageText({
    super.key,
    required this.text,
    required this.markdown,
    this.color,
  });

  final String text;

  /// The agent's answer: rendered as markdown.
  final bool markdown;

  /// The text colour on the bubble.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!markdown) {
      return Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(color: color),
      );
    }
    return MarkdownBody(
      data: messageForCopy(text, markdown: true),
      styleSheet: agentMarkdownStyle(theme, color: color),
      softLineBreak: true,
      imageBuilder: inertMarkdownImage,
    );
  }
}

/// An image in markdown the agent (or a pin) wrote is shown by its alt text
/// only, never loaded: an answer can carry text from a page or a mail, and
/// loading its image would call an address it names (a tracking pixel, or a
/// local file). A24 D10, from the desk stack's review.
Widget inertMarkdownImage(Uri uri, String? title, String? alt) {
  final label = (alt ?? '').trim().isNotEmpty
      ? alt!.trim()
      : (title ?? '').trim();
  return Text(
    label.isEmpty ? '[obraz]' : '[obraz: $label]',
    style: const TextStyle(fontStyle: FontStyle.italic),
  );
}

/// The SSML language marks a spoken answer may carry, which the phone strips
/// before rendering too.
final _ssmlLang = RegExp(
  r'<lang xml:lang="[a-z]{2,3}(?:-[A-Z]{2,4})?">|</lang>',
);

/// What a message shows and what its copy button copies: the agent's answer
/// as its markdown source without SSML marks, the owner's as typed.
String messageForCopy(String text, {required bool markdown}) =>
    markdown ? text.replaceAll(_ssmlLang, '') : text;

/// The markdown style of an agent's answer, the phone's
/// (`apps/voice_agent/lib/core/widgets/agent_markdown_style.dart`) on the
/// desk's theme.
MarkdownStyleSheet agentMarkdownStyle(ThemeData theme, {Color? color}) {
  final tt = theme.textTheme;
  final cs = theme.colorScheme;
  final fg = color ?? cs.onSurface;
  final base = tt.bodyMedium?.copyWith(height: 1.45, color: fg);
  final mono = TextStyle(
    fontFamily: 'Menlo',
    fontFamilyFallback: const ['monospace'],
    fontSize: (base?.fontSize ?? 14) - 1,
    color: fg,
  );
  final codeBg = cs.surfaceContainerLow;
  return MarkdownStyleSheet(
    p: base,
    pPadding: const EdgeInsets.only(bottom: 4),
    h1: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: fg),
    h1Padding: const EdgeInsets.only(top: 8, bottom: 4),
    h2: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: fg),
    h2Padding: const EdgeInsets.only(top: 8, bottom: 4),
    h3: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: fg),
    h3Padding: const EdgeInsets.only(top: 6, bottom: 2),
    h4: tt.titleSmall?.copyWith(color: fg),
    h5: tt.titleSmall?.copyWith(color: fg),
    h6: tt.titleSmall?.copyWith(color: fg),
    strong: const TextStyle(fontWeight: FontWeight.w700),
    em: const TextStyle(fontStyle: FontStyle.italic),
    a: TextStyle(color: cs.primary, decoration: TextDecoration.underline),
    code: mono.copyWith(backgroundColor: codeBg),
    codeblockDecoration: BoxDecoration(
      color: codeBg,
      borderRadius: BorderRadius.circular(8),
    ),
    codeblockPadding: const EdgeInsets.all(10),
    blockquoteDecoration: BoxDecoration(
      border: Border(left: BorderSide(color: cs.primary, width: 3)),
    ),
    blockquotePadding: const EdgeInsets.only(left: 10, top: 2, bottom: 2),
    blockquote: base?.copyWith(color: cs.onSurfaceVariant),
    listBullet: base,
    listIndent: 20,
    tableBody: base,
    tableBorder: TableBorder.all(color: cs.outlineVariant, width: 1),
    tableHead: const TextStyle(fontWeight: FontWeight.w700),
    tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: cs.outlineVariant, width: 1)),
    ),
  );
}

/// Copies a whole message to the clipboard (A18 D3): the agent's answer as
/// its markdown source, the owner's as typed. The icon turns into a tick for
/// a moment, so it says it worked without a message over the window.
class CopyMessageButton extends StatefulWidget {
  const CopyMessageButton({
    super.key,
    required this.text,
    required this.markdown,
    this.color,
  });

  final String text;
  final bool markdown;
  final Color? color;

  @override
  State<CopyMessageButton> createState() => _CopyMessageButtonState();
}

class _CopyMessageButtonState extends State<CopyMessageButton> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(text: messageForCopy(widget.text, markdown: widget.markdown)),
    );
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _copied ? 'Skopiowano' : 'Kopiuj',
      visualDensity: VisualDensity.compact,
      iconSize: 16,
      color: widget.color ?? Theme.of(context).colorScheme.outline,
      icon: Icon(_copied ? Icons.check : Icons.copy_outlined),
      onPressed: _copy,
    );
  }
}
