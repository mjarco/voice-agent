import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:desk_agent/features/common/files/tree_markdown.dart';

/// A part of a markdown text that stands on its own between empty lines:
/// where it starts and ends, and how many empty lines beyond the first one
/// are before it.
typedef MarkdownPart = ({int start, int end, int extra});

final _fence = RegExp(r'^ {0,3}(`{3,}(?=[^`]*$)|~{3,})');
final _fenceEnd = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*$');
final _item = RegExp(r'^\s*([-*+]|\d+[.)])\s');
final _indented = RegExp(r'^( {2,}|\t)');
final _definition = RegExp(
  r'^ {0,3}\[[^\]]+\]:[ \t]*\S+([ \t]+("[^"]*"|'
  r"'[^']*'"
  r'|\([^)]*\)))?[ \t]*$',
  multiLine: true,
);

/// Cuts [text] at its empty lines, but not inside a fenced block or a
/// comment, before an
/// indented line (it goes on with a list) or between two items of one list.
List<MarkdownPart> markdownParts(String text) {
  final parts = <MarkdownPart>[];
  int? start;
  var end = 0;
  var extra = 0;
  var empty = 0;
  var list = false;
  String? fence;
  var comment = false;
  var at = 0;
  for (final line in text.split('\n')) {
    final from = at;
    at += line.length + 1;
    final held = fence != null || comment;
    if (!held && line.trim().isEmpty) {
      empty++;
      continue;
    }
    final item = _item.hasMatch(line);
    if (start != null &&
        !held &&
        empty > 0 &&
        !_indented.hasMatch(line) &&
        !(list && item && empty == 1)) {
      parts.add((start: start, end: end, extra: extra));
      start = null;
    }
    if (start == null) {
      start = from;
      extra = parts.isEmpty || empty == 0 ? 0 : empty - 1;
      list = item;
    }
    empty = 0;
    end = from + line.length;
    if (comment) {
      comment = !line.contains('-->');
    } else if (fence == null) {
      fence = _fence.firstMatch(line)?.group(1);
      comment =
          fence == null &&
          line.trimLeft().startsWith('<!--') &&
          !line.contains('-->');
    } else {
      final mark = _fenceEnd.firstMatch(line)?.group(1);
      if (mark != null && mark[0] == fence[0] && mark.length >= fence.length) {
        fence = null;
      }
    }
  }
  if (start != null) parts.add((start: start, end: end, extra: extra));
  return parts;
}

/// The text of [controller] as it reads, going along with the writing (Z14):
/// it follows the caret until the owner scrolls away from it by hand, and
/// again once they scroll back to it, press "Wróć do pisania" or go to a day.
/// Each empty line beyond the first widens the space, which markdown alone
/// does not do.
class JournalPreview extends StatefulWidget {
  const JournalPreview({
    super.key,
    required this.path,
    required this.controller,
    required this.onOpenPath,
    this.onResume,
  });

  final String path;
  final TextEditingController controller;
  final void Function(String path) onOpenPath;

  /// "Wróć do pisania" was pressed: the keyboard goes back to the text.
  final VoidCallback? onResume;

  @override
  State<JournalPreview> createState() => JournalPreviewState();
}

class JournalPreviewState extends State<JournalPreview> {
  final _scroll = ScrollController();
  final _keys = <GlobalKey>[];
  late TextEditingValue _shown = widget.controller.value;
  late List<MarkdownPart> _parts = markdownParts(_shown.text);

  /// Whether it goes along with the caret, and whether a hand is on it now.
  bool follows = true;
  bool _byHand = false;
  bool _asked = false;

  /// The move made here last, while it goes on: any other is by hand.
  Object? _own;

  @override
  void initState() {
    super.initState();
    _growKeys();
    widget.controller.addListener(_changed);
    _goAlong(jump: true);
  }

  @override
  void didUpdateWidget(JournalPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_changed);
    widget.controller.addListener(_changed);
    // Another week: from where its caret is.
    _shown = widget.controller.value;
    _parts = markdownParts(_shown.text);
    _growKeys();
    follows = true;
    _byHand = false;
    _goAlong(jump: true);
  }

  void _growKeys() {
    while (_keys.length < _parts.length) {
      _keys.add(GlobalKey());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    final v = widget.controller.value;
    if (v.text == _shown.text && v.selection == _shown.selection) return;
    if (v.text != _shown.text) {
      setState(() => _parts = markdownParts(v.text));
      _growKeys();
    }
    _shown = v;
    if (follows) _goAlong();
  }

  /// Follows the caret again, from where it is.
  void resume() {
    if (!follows) setState(() => follows = true);
    _goAlong();
  }

  void _goAlong({bool jump = false}) {
    if (_asked) return;
    _asked = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _asked = false;
        if (!mounted || !follows || _byHand) return;
        final to = _missing();
        if (to == null) return;
        final own = _own = Object();
        void ended() {
          if (_own == own) _own = null;
        }

        if (jump) {
          _scroll.jumpTo(to);
          ended();
        } else {
          _scroll
              .animateTo(
                to,
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
              )
              .whenComplete(ended);
        }
      })
      ..scheduleFrame();
  }

  /// Where to scroll for the caret's place to be in sight; null when it is.
  double? _missing() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      return null;
    }
    final caret = widget.controller.selection.extentOffset;
    if (caret < 0 || _parts.isEmpty) return null;
    var i = _parts.lastIndexWhere((p) => p.start <= caret);
    if (i < 0) i = 0;
    final box = _keys[i].currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final p = _parts[i];
    // Its share of the part: near enough, as the text there wraps otherwise.
    final share = p.end == p.start
        ? 1.0
        : ((caret - p.start) / (p.end - p.start)).clamp(0.0, 1.0);
    final top = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    final y = top + box.size.height * share;
    final now = _scroll.position;
    // A line of room over it, two under it.
    final over = y - 32;
    final under = y + 48 - now.viewportDimension;
    final to = over < now.pixels
        ? over
        : under > now.pixels
        ? under
        : null;
    if (to == null) return null;
    final held = to.clamp(now.minScrollExtent, now.maxScrollExtent);
    return (held - now.pixels).abs() < 1 ? null : held;
  }

  bool _scrolled(ScrollNotification n) {
    // Not a wide table or a block of code moved sideways.
    if (n.depth != 0) return false;
    // A click on the scrollbar's track and the keys move it without a user's
    // direction; text grown shorter moves it from out of its range.
    if ((n is UserScrollNotification && n.direction != ScrollDirection.idle) ||
        (n is ScrollStartNotification &&
            _own == null &&
            !n.metrics.outOfRange)) {
      _byHand = true;
      _own = null;
    } else if (n is ScrollEndNotification && _byHand) {
      _byHand = false;
      final near = _missing() == null;
      if (near != follows) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => follows = near);
        });
        WidgetsBinding.instance.scheduleFrame();
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;
    // A link by reference may be defined in another part.
    final texts = [for (final p in _parts) text.substring(p.start, p.end)];
    bool code(String s) => s.split('\n').any(_fence.hasMatch);
    final definitions = [
      for (final s in texts)
        if (!code(s))
          for (final m in _definition.allMatches(s)) m.group(0)!,
    ].join('\n');
    final line = MediaQuery.textScalerOf(context).scale(20);
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _scrolled,
          child: NotificationListener<ScrollMetricsNotification>(
            // The window made lower, an image come late: still in sight.
            onNotification: (n) {
              if (n.depth == 0 && follows && !_byHand) _goAlong();
              return false;
            },
            child: SingleChildScrollView(
              key: const Key('journal-preview'),
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + 3 * line),
              // Its text is selected by the page's selection area.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, p) in _parts.indexed) ...[
                    if (i > 0) SizedBox(height: 8 + p.extra * line),
                    TreeMarkdown(
                      key: _keys[i],
                      path: widget.path,
                      text:
                          definitions.isEmpty ||
                              !texts[i].contains('[') ||
                              code(texts[i])
                          ? texts[i]
                          : '${texts[i]}\n\n$definitions',
                      selectable: false,
                      onOpenPath: widget.onOpenPath,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (!follows)
          Positioned(
            right: 16,
            bottom: 12,
            child: FilledButton.tonalIcon(
              key: const Key('journal-follow'),
              onPressed: () {
                resume();
                widget.onResume?.call();
              },
              icon: const Icon(Icons.south, size: 18),
              label: const Text('Wróć do pisania'),
            ),
          ),
      ],
    );
  }
}
