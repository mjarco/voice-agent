import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pin_lines.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/mentions/mention_words.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';
import 'package:desk_agent/features/common/message_text.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';

/// A pin's text as markdown, its task items (`- [ ] …`) as boxes to tick
/// (A14 D2). A tick is one call to personal-agent on that line, with the
/// item's text as the guard; the box shows the new state at once and the
/// answer replaces it. If the pin changed meanwhile, PA refuses
/// (`line_moved`): its message is shown and the pin is read again.
class PinText extends ConsumerStatefulWidget {
  const PinText({super.key, required this.pin});

  final PinDetail pin;

  @override
  ConsumerState<PinText> createState() => _PinTextState();
}

class _PinTextState extends ConsumerState<PinText> {
  /// Ticks sent and not answered yet: line → the state asked for.
  final Map<int, bool> _pending = {};

  /// The pin as the last tick answered it, until the next read arrives.
  PinDetail? _answered;

  PinDetail get _pin => _answered ?? widget.pin;

  @override
  void didUpdateWidget(PinText old) {
    super.didUpdateWidget(old);
    if (!identical(old.pin, widget.pin)) _answered = null;
  }

  Future<void> _tick(PinLine line, bool done) async {
    if (_pending.containsKey(line.n)) return;
    setState(() => _pending[line.n] = done);
    final id = _pin.recordId;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await ref
          .read(pinLineTickerProvider)
          .setLine(id, line, done: done);
      if (!mounted) return;
      setState(() {
        _pending.remove(line.n);
        _answered = saved;
      });
      // An edit opened next must start from the ticked text.
      ref.invalidate(pinDetailProvider(id));
    } catch (e) {
      if (!mounted) return;
      setState(() => _pending.remove(line.n));
      final String message;
      if (e is PinNotFoundException) {
        message = 'Tej pinezki już nie ma.';
        ref.invalidate(pinsProvider);
      } else if (e is PinRefusedException && e.code == 'line_moved') {
        message = e.message;
      } else {
        message = 'Nie odhaczono: ${e is PinsException ? e.message : e}';
      }
      ref.invalidate(pinDetailProvider(id));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = MarkdownStyleSheet.fromTheme(theme);
    final doneStyle = style.copyWith(
      p: style.p?.copyWith(
        decoration: TextDecoration.lineThrough,
        color: theme.colorScheme.outline,
      ),
    );

    final links = ref.watch(
      mentionsOfProvider(MentionRef(MentionRef.pin, _pin.recordId)),
    );
    void openLink(String _, String? href, String _) {
      final thing = href == null ? null : mentionOfHref(href);
      if (thing != null) openMention(ref, thing);
    }

    final children = <Widget>[];
    final prose = <String>[];
    void flush() {
      final text = prose.join('\n');
      prose.clear();
      if (text.trim().isEmpty) return;
      children.add(
        MarkdownBody(
          data: markdownWithMentions(text, links),
          onTapLink: openLink,
          selectable: true,
          softLineBreak: true,
          styleSheet: style,
          imageBuilder: inertMarkdownImage,
        ),
      );
    }

    for (final line in pinLines(_pin.text)) {
      if (!line.task) {
        prose.add(line.raw);
        continue;
      }
      flush();
      final done = _pending[line.n] ?? line.done;
      final sending = _pending.containsKey(line.n);
      children.add(
        Padding(
          padding: EdgeInsets.only(left: 12.0 * line.indent),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Checkbox(
                key: Key('pin-line-${line.n}'),
                value: done,
                onChanged: line.tickable && !sending
                    ? (v) => _tick(line, v ?? false)
                    : null,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: MarkdownBody(
                  data: line.text.isEmpty
                      ? ' '
                      : markdownWithMentions(line.text, links),
                  onTapLink: openLink,
                  selectable: true,
                  styleSheet: done ? doneStyle : style,
                  imageBuilder: inertMarkdownImage,
                ),
              ),
            ],
          ),
        ),
      );
    }
    flush();

    return Column(
      key: const Key('pin-text'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}
