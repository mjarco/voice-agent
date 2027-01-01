import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/chat_panel.dart';

void main() {
  testWidgets('the box and the content keep their state when the window '
      'crosses 900 px (A31)', (t) async {
    Future<void> width(double w) async {
      t.view.physicalSize = Size(w, 700);
      t.view.devicePixelRatio = 1;
      await t.pumpAndSettle();
    }

    addTearDown(t.view.reset);
    await width(1200);
    await t.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ChatBeside(
              chat: TextField(key: Key('box')),
              child: TextField(key: Key('search')),
            ),
          ),
        ),
      ),
    );
    await t.enterText(find.byKey(const Key('box')), 'w połowie');
    await t.enterText(find.byKey(const Key('search')), 'leczo');
    expect(find.byType(Row), findsWidgets);
    await width(700);
    EditableText text(String key) => t.widget<EditableText>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(EditableText),
          ),
        );
    expect(text('box').controller.text, 'w połowie');
    expect(text('search').controller.text, 'leczo');
  });
}
