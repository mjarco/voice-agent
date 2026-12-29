import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/features/journal/journal_text.dart';

void main() {
  final monday = DateTime(2026, 12, 28);
  final tuesday = DateTime(2026, 12, 29);

  test('a week goes under the year of its ISO number', () {
    expect(journalPath(monday), 'matters/dziennik/2026/2026-W53.md');
    expect(
      journalPath(DateTime(2027, 1, 4)),
      'matters/dziennik/2027/2027-W01.md',
    );
    // 30 December 2024 is in the first week of 2025.
    expect(
      journalPath(DateTime(2024, 12, 30)),
      'matters/dziennik/2025/2025-W01.md',
    );
    expect(isoWeekOf(DateTime(2026, 10, 26)).week, 44); // the clocks changed
  });

  test('a day gets its heading once, at its place', () {
    final one = withDay('', monday, tuesday);
    expect(
      one,
      '# Dziennik, tydzień 53 (28 grudnia – 3 stycznia)\n\n'
      '## wtorek, 29 grudnia\n\n',
    );
    expect(withDay(one, monday, tuesday), one);
    final written = '${one}Był hydraulik.\n';
    final two = withDay(written, monday, monday);
    expect(
      two.indexOf('## poniedziałek, 28 grudnia'),
      lessThan(two.indexOf('## wtorek')),
    );
    final later = withDay(two, monday, DateTime(2027, 1, 1));
    expect(later, endsWith('Był hydraulik.\n\n## piątek, 1 stycznia\n\n'));
  });

  test('the caret goes to the end of the day', () {
    final empty = withDay('', monday, tuesday);
    expect(endOfDay(empty, monday, tuesday), empty.length);
    const text =
        '## poniedziałek, 28 grudnia\n\nraz\n\n## wtorek, 29 grudnia\n\ndwa\n';
    expect(text.substring(0, endOfDay(text, monday, monday)), endsWith('raz'));
    expect(text.substring(0, endOfDay(text, monday, tuesday)), endsWith('dwa'));
    // An empty day between two others: under its heading, not the next one's.
    const gap = '## poniedziałek, 28 grudnia\n\n## wtorek, 29 grudnia\n\ndwa';
    expect(
      gap.substring(endOfDay(gap, monday, monday)),
      startsWith('## wtorek'),
    );
  });

  test('an empty day written by hand gets room before the next one', () {
    const tight =
        '## poniedziałek, 28 grudnia\n\n## wtorek, 29 grudnia\n\ndwa\n';
    final roomy = withDay(tight, monday, monday);
    final at = endOfDay(roomy, monday, monday);
    final typed = roomy.replaceRange(at, at, 'abc');
    expect(typed, contains('grudnia\n\nabc\n\n## wtorek'));
    expect(withDay(roomy, monday, monday), roomy);
  });

  test('the file has no empty days, and a week with no entry no file', () {
    final empty = withDay(withDay('', monday, monday), monday, tuesday);
    expect(journalFileText(empty, monday), '');
    expect(
      journalFileText('${empty}dwa', monday),
      '# Dziennik, tydzień 53 (28 grudnia – 3 stycznia)\n\n'
      '## wtorek, 29 grudnia\n\ndwa\n',
    );
    // A heading of the owner's own belongs to its day.
    const own = '## wtorek, 29 grudnia\n\n## Pomysły\n\n- a\n';
    expect(journalFileText(own, monday), own);
  });
}
