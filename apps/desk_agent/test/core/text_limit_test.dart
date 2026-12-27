import 'package:desk_agent/core/text_limit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _v(String s) => TextEditingValue(
  text: s,
  selection: TextSelection.collapsed(offset: s.length),
);

void main() {
  group('RuneLimit', () {
    final limit = RuneLimit(5);

    test('lets through what fits', () {
      expect(limit.formatEditUpdate(_v('abc'), _v('abcd')).text, 'abcd');
    });

    test('a key at the limit does nothing', () {
      expect(limit.formatEditUpdate(_v('abcde'), _v('abcdef')).text, 'abcde');
    });

    test('a paste past the limit keeps what fits', () {
      expect(limit.formatEditUpdate(_v('a'), _v('abcdefgh')).text, 'abcde');
    });

    test('a text already over the limit can still be shortened', () {
      expect(
        limit.formatEditUpdate(_v('abcdefg'), _v('abcdef')).text,
        'abcdef',
      );
      // ...but not grown.
      expect(
        limit.formatEditUpdate(_v('abcdefg'), _v('abcdefgh')).text,
        'abcdefg',
      );
    });

    test('a paste in the middle is cut, not the text after it', () {
      const old = TextEditingValue(
        text: 'abxy',
        selection: TextSelection.collapsed(offset: 2),
      );
      final out = limit.formatEditUpdate(old, _v('ab1234xy'));
      expect(out.text, 'ab1xy');
      expect(out.selection, const TextSelection.collapsed(offset: 3));
    });

    test('counts code points as PA does, not what the eye sees', () {
      // 👍🏽 is one glyph but two code points; ą is one.
      expect(limit.formatEditUpdate(_v('ąęó'), _v('ąęó👍🏽')).text, 'ąęó👍🏽');
      expect(limit.formatEditUpdate(_v('ąęół'), _v('ąęół👍🏽')).text, 'ąęół');
      // A paste is cut between whole characters, never inside one.
      expect(limit.formatEditUpdate(_v(''), _v('ąęół👍🏽x')).text, 'ąęół');
    });
  });

  testWidgets('the counter shows only near the limit', (t) async {
    final c = TextEditingController();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(
            controller: c,
            maxLength: 10,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            inputFormatters: [RuneLimit(10)],
            buildCounter: nearLimitCounter,
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), 'abc');
    await t.pump();
    expect(find.text('3/10'), findsNothing);
    await t.enterText(find.byType(TextField), 'abcdefgh');
    await t.pump();
    expect(find.text('8/10'), findsOneWidget);
  });
}
