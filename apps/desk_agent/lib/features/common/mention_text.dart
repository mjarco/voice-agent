import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/mention.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/mentions/mention_words.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';

/// A text of [source] with the words of its links to click (N5).
class MentionText extends ConsumerStatefulWidget {
  const MentionText(
    this.text, {
    super.key,
    required this.source,
    this.style,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final MentionRef source;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  ConsumerState<MentionText> createState() => _MentionTextState();
}

class _MentionTextState extends ConsumerState<MentionText> {
  /// One for each thing, kept while the text is shown: a row drawn anew
  /// between the press and the release must not lose the click.
  final _taps = <MentionRef, TapGestureRecognizer>{};

  TapGestureRecognizer _tap(MentionRef target) => _taps.putIfAbsent(
    target,
    () => TapGestureRecognizer()..onTap = () => openMention(ref, target),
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
    final pieces = cutByMentions(widget.text, links);
    if (pieces.every((p) => p.target == null)) {
      return Text(
        widget.text,
        style: widget.style,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      );
    }
    final color = Theme.of(context).colorScheme.primary;
    return Text.rich(
      TextSpan(
        children: [
          for (final p in pieces)
            if (p.target case final target?)
              TextSpan(
                text: p.text,
                style: TextStyle(color: color),
                mouseCursor: SystemMouseCursors.click,
                recognizer: _tap(target),
              )
            else
              TextSpan(text: p.text),
        ],
      ),
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}

/// On the page of [thing]: what its texts link to, and where it is mentioned
/// (N5). Nothing at all when it has neither.
class LinksPart extends ConsumerWidget {
  const LinksPart({super.key, required this.thing, this.wrap});

  final MentionRef thing;
  final Widget Function(Widget part)? wrap;

  Future<void> _remove(WidgetRef ref, BuildContext context, Mention m) async {
    final messenger = ScaffoldMessenger.of(context);
    final done = await ref.read(apiMentionsProvider).remove(m);
    ref.invalidate(mentionsProvider);
    if (done) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Nie usunięto linku.')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final out = ref.watch(mentionsOfProvider(thing));
    final inside = {
      for (final m in ref.watch(mentionedInProvider(thing))) m.source,
    };
    if (out.isEmpty && inside.isEmpty) return const SizedBox.shrink();
    Widget chip(MentionRef r, {VoidCallback? remove}) => InputChip(
      key: Key('link-${r.kind}-${r.id}'),
      label: Text(
        '${mentionKindPl(r.kind)}: '
        '${r.kind == MentionRef.file ? mentionFileName(r.id) : r.name}',
      ),
      tooltip: r.kind == MentionRef.file ? r.id : 'Otwórz',
      onPressed: () => openMention(ref, r),
      onDeleted: remove,
      deleteButtonTooltipMessage: 'Usuń link, tekst zostaje',
    );
    List<Widget> group(String title, List<Widget> chips) => [
      if (chips.isNotEmpty) ...[
        Text(title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: chips),
      ],
    ];
    final part = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...group('Linki', [
          for (final m in out)
            chip(
              m.target,
              // A file's link is in its text, and goes with it.
              remove: thing.kind == MentionRef.file
                  ? null
                  : () => _remove(ref, context, m),
            ),
        ]),
        if (out.isNotEmpty && inside.isNotEmpty) const SizedBox(height: 12),
        ...group('Wspomniane w', [for (final s in inside) chip(s)]),
      ],
    );
    return wrap?.call(part) ?? part;
  }
}

/// Says once that a saved text lost its links; in the window's shell.
void listenForLostMentions(WidgetRef ref, BuildContext context) {
  ref.listen(mentionsNotKeptProvider, (_, _) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Tekst zapisany, ale linku nie udało się.'),
        ),
      );
  });
}
