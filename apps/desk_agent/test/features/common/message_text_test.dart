import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/features/common/message_text.dart';

void main() {
  testWidgets('an image in an answer shows its alt text and is not loaded '
      '(A24 D10)', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MessageText(
          text: 'Zobacz ![wykres](https://example.com/p.png) i '
              '![](file:///etc/hosts)',
          markdown: true,
        ),
      ),
    ));
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('[obraz: wykres]'), findsOneWidget);
    expect(find.textContaining('[obraz]'), findsOneWidget);
  });
}
