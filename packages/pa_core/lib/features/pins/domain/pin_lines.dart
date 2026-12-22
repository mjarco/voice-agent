import 'package:pa_core/core/models/pin.dart';

/// One line of a pin's text, numbered from 0 as personal-agent numbers it
/// for a tick (`internal/domain/pin/checklist.go`, ADR-API-130 there). A
/// Markdown task item (`- [ ] milk`, `- [x] bread`) is [task]; its [text] is
/// what follows the box, trimmed, and is sent back as the guard of a tick.
class PinLine {
  const PinLine({
    required this.n,
    required this.raw,
    this.task = false,
    this.done = false,
    this.text = '',
    this.indent = 0,
  });

  final int n;

  /// The line as it stands in the text.
  final String raw;
  final bool task;
  final bool done;
  final String text;

  /// The leading whitespace of a task item, in characters (a nested item).
  final int indent;

  /// A task item with text, which personal-agent can tick.
  bool get tickable => task && text.isNotEmpty;
}

// personal-agent's `taskLine`, with RE2's ASCII `\s` spelled out.
final _taskLine = RegExp(
  r'^([ \t\f\r]*[-*+][ \t\f\r]+\[)([ xX])(\][ \t\f\r]+)(.*)$',
);

/// [text]'s lines, the task items among them marked, as personal-agent reads
/// them (Windows line ends count as one).
List<PinLine> pinLines(String text) {
  final raw = text.replaceAll('\r\n', '\n').split('\n');
  return [for (var n = 0; n < raw.length; n++) _line(n, raw[n])];
}

PinLine _line(int n, String raw) {
  final m = _taskLine.firstMatch(raw);
  if (m == null) return PinLine(n: n, raw: raw);
  final head = m.group(1)!;
  return PinLine(
    n: n,
    raw: raw,
    task: true,
    done: m.group(2) != ' ',
    text: m.group(4)!.trim(),
    indent: head.length - head.trimLeft().length,
  );
}

/// Ticks or unticks one task item of a pin, in personal-agent, by its line
/// (`POST /pins/{id}/lines/{n}/check|uncheck`). The item's text goes with it,
/// so a tick never lands on another line after an edit: PA refuses it with
/// a `line_moved` [PinRefusedException](pins_repository.dart). Answers the
/// pin as saved.
abstract class PinLineTicker {
  Future<PinDetail> setLine(
    String recordId,
    PinLine line, {
    required bool done,
  });
}
