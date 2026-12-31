import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/features/journal/journal_preview.dart';

void main() {
  List<(String, int)> parts(String text) => [
    for (final p in markdownParts(text))
      (text.substring(p.start, p.end), p.extra),
  ];

  test('empty lines beyond the first are counted', () {
    expect(parts('\n\n# A\n\nb\nc\n\n\n\nd\n'), [
      ('# A', 0),
      ('b\nc', 0),
      ('d', 2),
    ]);
  });

  test('a fenced block and a list stay whole', () {
    expect(parts('```\na\n\n\nb\n```\n\nc'), [
      ('```\na\n\n\nb\n```', 0),
      ('c', 0),
    ]);
    expect(parts('1. a\n\n   dalej\n\n2. b\n\n\n- c\n\nd'), [
      ('1. a\n\n   dalej\n\n2. b', 0),
      ('- c', 1),
      ('d', 0),
    ]);
  });

  test('no text, no parts; a fence left open goes to the end', () {
    expect(parts('\n \n'), isEmpty);
    expect(parts('a\n\n~~~\nb\n\nc'), [('a', 0), ('~~~\nb\n\nc', 0)]);
  });

  test('a comment stays whole; code on one line opens no fence; a fence with '
      'a language closes none', () {
    expect(parts('<!-- a\n\nb -->\n\nc'), [('<!-- a\n\nb -->', 0), ('c', 0)]);
    expect(parts('```kod```\n\nb'), [('```kod```', 0), ('b', 0)]);
    expect(parts('```\na\n```dart\n\nb\n```\n\nc'), [
      ('```\na\n```dart\n\nb\n```', 0),
      ('c', 0),
    ]);
  });
}
