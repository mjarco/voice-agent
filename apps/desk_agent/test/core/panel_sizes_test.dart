import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/core/panel_sizes.dart';

void main() {
  const box = Key('box');
  const edge = Key('resize-x');

  Future<void> pump(WidgetTester t) async {
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ResizableHeight(
                name: 'x',
                initial: 300,
                min: 200,
                max: 500,
                child: SizedBox.expand(key: box),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('dragged within its limits, kept, and back with a double '
      'click', (t) async {
    SharedPreferences.setMockInitialValues({});
    await pump(t);
    double height() => t.getSize(find.byKey(box)).height;
    expect(height(), 300);
    await t.timedDrag(
      find.byKey(edge),
      const Offset(0, 100),
      const Duration(milliseconds: 200),
    );
    await t.pumpAndSettle();
    final set = height();
    expect(set, inInclusiveRange(370, 400));
    await pump(t);
    expect(height(), set, reason: 'kept for the next start');
    await t.drag(find.byKey(edge), const Offset(0, 900));
    await t.pumpAndSettle();
    expect(height(), 500);
    await t.tap(find.byKey(edge));
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.byKey(edge));
    await t.pumpAndSettle();
    expect(height(), 300);
    await pump(t);
    expect(height(), 300);
  });

  testWidgets('a broken value kept gives the default', (t) async {
    SharedPreferences.setMockInitialValues({
      PanelSizesController.prefsKey: '[1',
    });
    await pump(t);
    expect(t.getSize(find.byKey(box)).height, 300);
  });
}
