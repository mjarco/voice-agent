import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Stops a field at [max] Unicode code points, as personal-agent counts
/// (`PaLimits`). Flutter's own `maxLength` counts what the eye sees (an
/// emoji with a skin tone is one, PA counts two), so it alone lets through
/// text PA refuses.
class RuneLimit extends TextInputFormatter {
  RuneLimit(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final now = newValue.text.runes.length;
    // What fits passes, and so does any edit that does not grow the text: a
    // name already over the limit (written before PA had it, or by PA itself)
    // can still be shortened.
    if (now <= max || now <= oldValue.text.runes.length) return newValue;
    // Too long: cut the inserted part only, never the text around it, and
    // between whole characters (an emoji is never cut from its skin tone).
    final before = oldValue.text;
    final after = newValue.text;
    var head = 0;
    while (head < before.length &&
        head < after.length &&
        before.codeUnitAt(head) == after.codeUnitAt(head)) {
      head++;
    }
    var tail = 0;
    while (tail < before.length - head &&
        tail < after.length - head &&
        before.codeUnitAt(before.length - 1 - tail) ==
            after.codeUnitAt(after.length - 1 - tail)) {
      tail++;
    }
    // Keep surrogate pairs whole at the edges of the inserted part.
    if (head > 0 && _isLead(after.codeUnitAt(head - 1))) head--;
    if (tail > 0 && _isTrail(after.codeUnitAt(after.length - tail))) tail--;
    final prefix = after.substring(0, head);
    final suffix = after.substring(after.length - tail);
    final room = max - prefix.runes.length - suffix.runes.length;
    if (room <= 0) return oldValue;
    final kept = StringBuffer();
    var count = 0;
    for (final c in after.substring(head, after.length - tail).characters) {
      count += c.runes.length;
      if (count > room) break;
      kept.write(c);
    }
    final text = '$prefix$kept$suffix';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: prefix.length + kept.length),
    );
  }

  static bool _isLead(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
  static bool _isTrail(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;
}

/// The counter under a limited field, shown only near the limit (from 80 %
/// of it on), so a field of 1000 characters does not carry "0/1000".
Widget? nearLimitCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) {
  if (maxLength == null || currentLength < maxLength * 0.8) return null;
  return Text(
    '$currentLength/$maxLength',
    style: Theme.of(context).textTheme.bodySmall,
  );
}
