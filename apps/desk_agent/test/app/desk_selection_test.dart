import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';

import 'keyboard_model_test.dart' show open, pumpApp;
import 'keys.dart';

/// A34 D1: any text of a section and its pages selects with the mouse
/// ("nadal nie wszędzie mogę zaznaczyć tekst"), and the keys work after a
/// click as before.

/// The desk's platform: a mouse drag selects and ⌘C copies as on the Mac.
final macOS = TargetPlatformVariant.only(TargetPlatform.macOS);

final opened = <String>[];
final tapped = <String>[];

Widget _page() => ShortcutScope(
  child: Scaffold(
    // Away from the page's left edge, where the back swipe of the Mac's
    // page transition takes a drag.
    body: ListView(
      padding: const EdgeInsets.all(40),
      children: [
        KeyRow(
          index: 0,
          id: 'a',
          onOpen: () => opened.add('a'),
          child: ListTile(
            title: const Text('Pierwszy wiersz listy'),
            onTap: () => tapped.add('a'),
          ),
        ),
        KeyRow(
          index: 1,
          id: 'b',
          onOpen: () => opened.add('b'),
          child: const ListTile(title: Text('Drugi wiersz listy')),
        ),
        const TextField(key: Key('field')),
        const SelectionArea(child: Text('Dymek rozmowy', key: Key('bubble'))),
      ],
    ),
  ),
);

/// Drags the mouse across [finder]'s text, from its left edge to its right.
Future<void> dragAcross(WidgetTester t, Finder finder) async {
  final box = t.getRect(finder);
  final g = await t.startGesture(
    box.centerLeft + const Offset(1, 0),
    kind: PointerDeviceKind.mouse,
  );
  await t.pump();
  await g.moveTo(box.centerRight - const Offset(1, 0));
  await t.pump();
  await g.up();
  await t.pumpAndSettle();
}

/// A mouse press held [hold] on [at], as a real click lasts.
Future<void> heldClick(WidgetTester t, Offset at, Duration hold) async {
  final g = await t.startGesture(at, kind: PointerDeviceKind.mouse);
  await t.pump(hold);
  await g.up();
  await t.pumpAndSettle();
}

void main() {
  setUp(() {
    opened.clear();
    tapped.clear();
  });

  testWidgets('the text of a row selects with the mouse and ⌘C copies it', (
    t,
  ) async {
    await pumpApp(t);
    await open(t, _page());
    final copied = mockClipboardWrites(t);
    await dragAcross(t, find.text('Pierwszy wiersz listy'));
    await press(t, LogicalKeyboardKey.keyC, meta: true);
    expect(copied, ['Pierwszy wiersz listy']);
  }, variant: macOS);

  testWidgets('after a click on a row the arrows, Enter and the row\'s tap '
      'work as before', (t) async {
    await pumpApp(t);
    await open(t, _page());
    await t.tap(find.text('Pierwszy wiersz listy'));
    await t.pumpAndSettle();
    expect(tapped, ['a']);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.enter);
    expect(opened, ['b']);
  });

  testWidgets('a click into a field gives the field the typing', (t) async {
    await pumpApp(t);
    await open(t, _page());
    await t.tap(find.byKey(const Key('field')));
    await t.pumpAndSettle();
    final field = t.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('field')),
        matching: find.byType(EditableText),
      ),
    );
    expect(field.focusNode.hasFocus, isTrue);
    await t.enterText(find.byKey(const Key('field')), 'abc');
    await press(t, LogicalKeyboardKey.enter);
    expect(opened, isEmpty, reason: 'Enter in the field is the field\'s');
  });

  testWidgets('a drag selects the text of the page shown, never of the '
      'section under it', (t) async {
    await pumpApp(t);
    // Dziś, under the page, has its own text in the middle of the area.
    await open(t, const Scaffold(body: Center(child: Text('Na wierzchu'))));
    final copied = mockClipboardWrites(t);
    await dragAcross(t, find.text('Na wierzchu'));
    await press(t, LogicalKeyboardKey.keyC, meta: true);
    expect(copied, ['Na wierzchu']);
  }, variant: macOS);

  testWidgets('a bubble with its own selection area copies only its own '
      'text', (t) async {
    await pumpApp(t);
    await open(t, _page());
    final copied = mockClipboardWrites(t);
    await dragAcross(t, find.byKey(const Key('bubble')));
    await press(t, LogicalKeyboardKey.keyC, meta: true);
    expect(copied, ['Dymek rozmowy']);
  }, variant: macOS);

  testWidgets('a click held on a page\'s text leaves the keys to the window '
      '(review of D1: one area around the window took them)', (t) async {
    final c = await pumpApp(t);
    await open(t, _page());
    await heldClick(
      t,
      t.getCenter(find.text('Drugi wiersz listy')),
      const Duration(milliseconds: 150),
    );
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.enter);
    expect(opened, ['a']);
    await press(t, LogicalKeyboardKey.digit3, meta: true);
    expect(activeTabContainer(c).read(selectedSectionProvider), isNot(DeskSection.dzis));
  }, variant: macOS);

  testWidgets('the rail is outside every selection area, and a click on it '
      'leaves the keys working', (t) async {
    final c = await pumpApp(t);
    final rail = find.byType(NavigationRail);
    expect(
      find.ancestor(of: rail, matching: find.byType(SelectionArea)),
      findsNothing,
    );
    final r = t.getRect(rail);
    await heldClick(
      t,
      Offset(r.center.dx, r.bottom - 120),
      const Duration(milliseconds: 150),
    );
    await press(t, LogicalKeyboardKey.digit3, meta: true);
    expect(activeTabContainer(c).read(selectedSectionProvider), isNot(DeskSection.dzis));
  }, variant: macOS);

  testWidgets('a click on a page\'s text puts no focus ring round the page '
      '(seen live on the Mac)', (t) async {
    await pumpApp(t);
    await open(t, _page());
    // The keyboard in use: the ring shows only then.
    await press(t, LogicalKeyboardKey.arrowDown);
    await heldClick(
      t,
      t.getCenter(find.text('Drugi wiersz listy')),
      const Duration(milliseconds: 150),
    );
    await press(t, LogicalKeyboardKey.shiftLeft);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('focus-ring')), findsNothing);
  }, variant: macOS);

  // Z3 D1: "gdy jesteśmy w polu tekstowym to strzałki powinny przenosić
  // kursor góra, dół". On the Mac the keys come back from the platform as
  // selectors; elsewhere the framework maps them itself.
  Future<TextEditingController> openEditor(WidgetTester t) async {
    final text = TextEditingController(text: 'aaaa\nbbbb\ncccc');
    addTearDown(text.dispose);
    await pumpApp(t);
    await open(
      t,
      Scaffold(
        body: TextField(controller: text, autofocus: true, maxLines: null),
      ),
    );
    text.selection = const TextSelection.collapsed(offset: 7);
    await t.pump();
    return text;
  }

  testWidgets('↑ and ↓ move the caret in a field of a page, ⇧ selects', (
    t,
  ) async {
    final text = await openEditor(t);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(text.selection, const TextSelection.collapsed(offset: 2));
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(text.selection, const TextSelection.collapsed(offset: 12));
    await press(t, LogicalKeyboardKey.arrowUp, shift: true);
    expect(
      text.selection,
      const TextSelection(baseOffset: 12, extentOffset: 7),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('↑ and ↓ move the caret as macOS sends them', (t) async {
    final text = await openEditor(t);
    Future<void> selector(String name) async {
      final client =
          (t.testTextInput.log
                  .lastWhere((m) => m.method == 'TextInput.setClient')
                  .arguments
              as List)[0];
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.textInput.name,
        SystemChannels.textInput.codec.encodeMethodCall(
          MethodCall('TextInputClient.performSelectors', [
            client,
            [name],
          ]),
        ),
        (_) {},
      );
      await t.pump();
    }

    await selector('moveUp:');
    expect(text.selection, const TextSelection.collapsed(offset: 2));
    await selector('moveDown:');
    expect(text.selection, const TextSelection.collapsed(offset: 7));
    await selector('moveDownAndModifySelection:');
    expect(
      text.selection,
      const TextSelection(baseOffset: 7, extentOffset: 12),
    );
  }, variant: macOS);
}
