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
    if (newValue.text.runes.length <= max) return newValue;
    // A paste past the limit keeps what fits, whole characters only (an
    // emoji is never cut from its skin tone); a key at the limit does
    // nothing.
    if (oldValue.text.runes.length >= max) return oldValue;
    final kept = StringBuffer();
    var count = 0;
    for (final c in newValue.text.characters) {
      count += c.runes.length;
      if (count > max) break;
      kept.write(c);
    }
    final text = kept.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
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
