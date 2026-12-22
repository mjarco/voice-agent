import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/menu_bar/display_pick.dart';

void main() {
  // The built-in display (primary) and an external one to its left, taller.
  const builtIn = Rect.fromLTWH(0, 25, 1512, 957);
  const externalLeft = Rect.fromLTWH(-2560, -415, 2560, 1415);
  // An external display stacked above the built-in one.
  const above = Rect.fromLTWH(0, -1415, 2560, 1415);

  group('displayFor', () {
    test('picks the display whose column holds the click', () {
      final displays = [builtIn, externalLeft];
      expect(displayFor(displays, const Offset(-400, -400)), externalLeft);
      expect(displayFor(displays, const Offset(1400, 10)), builtIn);
    });

    test('the cursor y off by a display does not matter side by side', () {
      // getCursorScreenPoint's y is approximate on displays of other heights.
      expect(
        displayFor([builtIn, externalLeft], const Offset(-100, 900)),
        externalLeft,
      );
    });

    test('stacked displays are told apart by y', () {
      final displays = [builtIn, above];
      expect(displayFor(displays, const Offset(300, -1430)), above);
      expect(displayFor(displays, const Offset(300, 10)), builtIn);
    });

    test('a point off every display falls to the nearest column', () {
      expect(
        displayFor([builtIn, externalLeft], const Offset(1600, 10)),
        builtIn,
      );
    });

    test('no displays, no pick', () {
      expect(displayFor(const [], Offset.zero), isNull);
    });
  });

  group('popoverOrigin', () {
    const size = Size(380, 480);

    test('centres the popover under the icon, below the menu bar', () {
      expect(
        popoverOrigin(externalLeft, -1000, size),
        const Offset(-1190, -407),
      );
    });

    test('keeps it inside the right edge', () {
      expect(popoverOrigin(builtIn, 1500, size), const Offset(1124, 33));
    });

    test('keeps it inside the left edge', () {
      expect(
        popoverOrigin(externalLeft, -2555, size),
        const Offset(-2552, -407),
      );
    });
  });

  group('centeredOn', () {
    test('centres the full window on a large display', () {
      expect(
        centeredOn(externalLeft, const Size(1180, 760)),
        const Rect.fromLTWH(-1870, -87.5, 1180, 760),
      );
    });

    test('shrinks it to fit a small display', () {
      final r = centeredOn(
        const Rect.fromLTWH(0, 25, 1000, 700),
        const Size(1180, 760),
      );
      expect(r, const Rect.fromLTWH(24, 49, 952, 652));
    });
  });
}
