import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// Where the menu-bar window goes on a computer with several displays (A8).
///
/// All rectangles and points are in `window_manager`'s coordinates: x grows to
/// the right from the left edge of the primary display, y grows downwards from
/// its top. `screen_retriever`'s `visiblePosition` / `visibleSize` and the
/// cursor's x are in the same frame; the cursor's y is approximate on displays
/// of different heights, so the x decides and y only breaks a tie between
/// displays stacked one above the other.

/// The display whose visible area holds [anchor] horizontally; among several
/// (stacked displays), the one whose top is nearest to it. A point off every
/// display falls to the horizontally nearest one. Null only for no displays.
Rect? displayFor(List<Rect> displays, Offset anchor) {
  if (displays.isEmpty) return null;
  final inColumn = displays
      .where((d) => anchor.dx >= d.left && anchor.dx < d.right)
      .toList();
  if (inColumn.isEmpty) {
    return _minBy(displays, (d) => _gap(anchor.dx, d.left, d.right));
  }
  if (inColumn.length == 1) return inColumn.single;
  // The click is in a menu bar, just above a display's visible top.
  return _minBy(inColumn, (d) => (d.top - anchor.dy).abs());
}

/// The popover's top-left corner: centred under [anchorX] (the clicked icon),
/// just below the menu bar, kept inside [display] with [margin].
Offset popoverOrigin(
  Rect display,
  double anchorX,
  Size size, {
  double margin = 8,
}) {
  final minX = display.left + margin;
  final maxX = math.max(minX, display.right - size.width - margin);
  final x = (anchorX - size.width / 2).clamp(minX, maxX);
  return Offset(x.toDouble(), display.top + margin);
}

/// The full window on [display]: [preferred] shrunk to fit with [margin] on
/// each side, centred in the visible area.
Rect centeredOn(Rect display, Size preferred, {double margin = 24}) {
  final w = math.min(preferred.width, display.width - 2 * margin);
  final h = math.min(preferred.height, display.height - 2 * margin);
  return Rect.fromLTWH(
    display.left + (display.width - w) / 2,
    display.top + (display.height - h) / 2,
    w,
    h,
  );
}

double _gap(double v, double lo, double hi) =>
    v < lo ? lo - v : (v >= hi ? v - hi : 0);

Rect _minBy(List<Rect> rects, double Function(Rect) key) =>
    rects.reduce((a, b) => key(b) < key(a) ? b : a);
