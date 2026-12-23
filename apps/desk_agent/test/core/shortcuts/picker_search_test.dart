import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/shortcuts/picker_search.dart';

import '../../app/keys.dart';

void main() {
  Widget picker(List<String> picked) => MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PickerSearch(
                onEnter: () => picked.add('first'),
                child: const TextField(key: Key('search'), autofocus: true),
              ),
              for (final name in ['Jajecznica', 'Owsianka'])
                ListTile(
                  key: Key('pick-$name'),
                  title: Text(name),
                  onTap: () => picked.add(name),
                ),
            ],
          ),
        ),
      );

  bool focusedIn(WidgetTester t, String key) {
    final node = FocusManager.instance.primaryFocus;
    final ctx = node?.context;
    if (ctx == null) return false;
    var found = false;
    ctx.visitAncestorElements((e) {
      if (e.widget.key == Key(key)) found = true;
      return !found;
    });
    return found || ctx.widget.key == Key(key);
  }

  testWidgets('Enter in the field picks the first result (A29)', (t) async {
    final picked = <String>[];
    await t.pumpWidget(picker(picked));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('search')), 'ja');
    await press(t, LogicalKeyboardKey.enter);
    expect(picked, ['first']);
  });

  testWidgets('↓ goes from the field to the results, ↓ walks them and '
      'Enter picks the one with the focus (A29)', (t) async {
    final picked = <String>[];
    await t.pumpWidget(picker(picked));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(focusedIn(t, 'pick-Jajecznica'), isTrue);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(focusedIn(t, 'pick-Owsianka'), isTrue);
    await press(t, LogicalKeyboardKey.enter);
    expect(picked, ['Owsianka']);
  });
}
