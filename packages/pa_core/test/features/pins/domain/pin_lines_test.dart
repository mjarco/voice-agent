import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/pins/domain/pin_lines.dart';

void main() {
  group('pinLines', () {
    test('numbers every line and marks task items', () {
      final lines = pinLines(
        '# Zakupy\n- [ ] mleko\n- [x] chleb\nzwykły tekst',
      );
      expect(lines.map((l) => l.n), [0, 1, 2, 3]);
      expect(lines.map((l) => l.task), [false, true, true, false]);
      expect(lines[1].done, isFalse);
      expect(lines[1].text, 'mleko');
      expect(lines[2].done, isTrue);
      expect(lines[2].text, 'chleb');
    });

    test('takes the markers and the capital X personal-agent takes', () {
      final lines = pinLines('* [X] a\n+ [ ] b\n1. [ ] c\n-[ ] d');
      expect(lines[0].task && lines[0].done, isTrue);
      expect(lines[1].task, isTrue);
      expect(lines[2].task, isFalse, reason: 'numbered items are not tasks');
      expect(lines[3].task, isFalse, reason: 'a space must follow the marker');
    });

    test('counts Windows line ends once, as personal-agent does', () {
      final lines = pinLines('a\r\n- [ ] b\r\n');
      expect(lines, hasLength(3));
      expect(lines[1].text, 'b');
    });

    test('keeps the indent of a nested item and trims its text', () {
      final line = pinLines('  - [ ]   jajka  ').single;
      expect(line.indent, 2);
      expect(line.text, 'jajka');
      expect(line.tickable, isTrue);
    });

    test('an empty item cannot be ticked', () {
      final line = pinLines('- [ ] ').single;
      expect(line.task, isTrue);
      expect(line.tickable, isFalse);
    });
  });
}
