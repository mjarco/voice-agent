import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/words/mention_words.dart';
import 'package:voice_agent/core/providers/mentions_provider.dart';

/// A text of [source] with the words of its links to tap (N6 of
/// 2027-01/01-linked-things).
class MentionText extends ConsumerStatefulWidget {
  const MentionText(
    this.text, {
    super.key,
    required this.source,
    this.style,
    this.linkStyle,
    this.selectable = false,
  });

  final String text;
  final MentionRef source;
  final TextStyle? style;

  /// Of the words to tap; the accent by default.
  final TextStyle? linkStyle;
  final bool selectable;

  @override
  ConsumerState<MentionText> createState() => _MentionTextState();
}

class _MentionTextState extends ConsumerState<MentionText> {
  /// One for each thing, kept while the text is shown: a row drawn anew
  /// between the touch and its end must not lose the tap.
  final _taps = <MentionRef, TapGestureRecognizer>{};

  TapGestureRecognizer _tap(MentionRef target) => _taps.putIfAbsent(
    target,
    () => TapGestureRecognizer()
      ..onTap = () => openMention(context, ref, target),
  );

  @override
  void dispose() {
    for (final t in _taps.values) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final links = ref.watch(mentionsOfProvider(widget.source));
    final linked =
        widget.linkStyle ??
        TextStyle(color: Theme.of(context).colorScheme.primary);
    final span = TextSpan(
      children: [
        for (final p in cutByMentions(widget.text, links))
          if (p.target case final target?)
            TextSpan(text: p.text, style: linked, recognizer: _tap(target))
          else
            TextSpan(text: p.text),
      ],
    );
    return widget.selectable
        ? SelectableText.rich(span, style: widget.style)
        : Text.rich(span, style: widget.style);
  }
}

/// On the page of [thing]: what its texts link to, and where it is mentioned.
/// Nothing at all when it has neither.
class LinksPart extends ConsumerWidget {
  const LinksPart({
    super.key,
    required this.thing,
    this.padding = const EdgeInsets.fromLTRB(24, 14, 16, 4),
    this.onOpen,
  });

  final MentionRef thing;
  final EdgeInsets padding;

  /// Opens a link where this widget's own page is not the one to open from (a
  /// sheet, which closes first).
  final void Function(MentionRef target)? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final out = {
      for (final m in ref.watch(mentionsOfProvider(thing))) m.target,
    };
    final inside = {
      for (final m in ref.watch(mentionedInProvider(thing))) m.source,
    };
    if (out.isEmpty && inside.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    List<Widget> group(String title, Set<MentionRef> things) => [
      if (things.isNotEmpty) ...[
        Text(
          title.toUpperCase(),
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurfaceVariant,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final t in things)
              ActionChip(
                key: Key('link-${t.kind}-${t.id}'),
                label: Text(
                  '${mentionKindPl(t.kind)}: '
                  '${t.kind == MentionRef.file ? mentionFileName(t.id) : t.name}',
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () =>
                    onOpen == null ? openMention(context, ref, t) : onOpen!(t),
              ),
          ],
        ),
      ],
    ];
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...group('Linki', out),
          if (out.isNotEmpty && inside.isNotEmpty) const SizedBox(height: 8),
          ...group('Wspomniane w', inside),
        ],
      ),
    );
  }
}
