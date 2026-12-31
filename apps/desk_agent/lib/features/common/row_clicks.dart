import 'package:flutter/services.dart';

/// Whether a click on a row of a list with a preview beside it opens the row
/// (Z9 D2): a second click within half a second, a ⌘-click (a new tab), and
/// Enter or Space on a row that has the keyboard's focus. Counted by hand, as
/// a double-tap recognizer would hold back every single click.
class RowClicks {
  (String, DateTime)? _last;

  bool opens(String id) {
    final now = DateTime.now();
    final last = _last;
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final opens =
        HardwareKeyboard.instance.isMetaPressed ||
        keys.contains(LogicalKeyboardKey.enter) ||
        keys.contains(LogicalKeyboardKey.numpadEnter) ||
        keys.contains(LogicalKeyboardKey.space) ||
        (last != null &&
            last.$1 == id &&
            now.difference(last.$2).inMilliseconds < 500);
    _last = opens ? null : (id, now);
    return opens;
  }
}
