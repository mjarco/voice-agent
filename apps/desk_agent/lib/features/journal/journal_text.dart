import 'package:desk_agent/core/day_words.dart';

/// The journal's files (Z6.1; the owner's "jakaś wydzielona gałąź w matters
/// może plik na każdy tydzień"): one markdown file per week from Monday, with
/// a heading per day, under the year of its ISO week.

/// The folder of the journal in the owner's tree: a plain folder of
/// `matters`, which belongs to no matter.
const journalFolder = 'matters/dziennik';

/// The ISO 8601 year and number of the week from [monday]: those of its
/// Thursday, so 28 December 2026 to 3 January 2027 is 2026-W53.
({int year, int week}) isoWeekOf(DateTime monday) {
  final thursday = DateTime.utc(monday.year, monday.month, monday.day + 3);
  final days = thursday.difference(DateTime.utc(thursday.year)).inDays;
  return (year: thursday.year, week: days ~/ 7 + 1);
}

/// The tree path of the week from [monday]: `matters/dziennik/2026/2026-W53.md`.
String journalPath(DateTime monday) {
  final w = isoWeekOf(monday);
  final n = w.week.toString().padLeft(2, '0');
  return '$journalFolder/${w.year}/${w.year}-W$n.md';
}

/// `## wtorek, 29 grudnia`.
String dayHeading(DateTime day) =>
    '## ${weekdays[day.weekday - 1]}, ${dayMonth(day)}';

/// The first line of a new week's file.
String journalTitle(DateTime monday) =>
    '# Dziennik, tydzień ${isoWeekOf(monday).week} (${weekTitle(monday)})';

/// Where each day of the week from [monday] stands in [text]: [start] at its
/// heading, [body] after the heading's line, [end] at the next day's heading
/// or the end of the text.
List<({DateTime day, int start, int body, int end})> journalDays(
  String text,
  DateTime monday,
) {
  final headings = {
    for (var i = 0; i < 7; i++)
      dayHeading(dayAfter(monday, i)).toLowerCase(): dayAfter(monday, i),
  };
  final found = <({DateTime day, int start, int body})>[];
  var at = 0;
  for (final line in text.split('\n')) {
    final next = at + line.length + 1;
    final day = headings[line.trim().toLowerCase()];
    if (day != null) {
      found.add((day: day, start: at, body: next.clamp(0, text.length)));
    }
    at = next;
  }
  return [
    for (final (i, f) in found.indexed)
      (
        day: f.day,
        start: f.start,
        body: f.body,
        end: i + 1 < found.length ? found[i + 1].start : text.length,
      ),
  ];
}

/// [text] with a heading for [day], at its place among the days; unchanged
/// when it has one, but for the empty lines that writing under an empty day
/// needs. An empty text gets the week's title first.
String withDay(String text, DateTime monday, DateTime day) {
  final days = journalDays(text, monday);
  final own = days.where((d) => d.day == day).firstOrNull;
  if (own != null) {
    if (text.substring(own.body, own.end).trim().isNotEmpty) return text;
    final rest = text.substring(own.end);
    return '${text.substring(0, own.body).trimRight()}\n\n'
        '${rest.isEmpty ? '' : '\n\n$rest'}';
  }
  final later = days.where((d) => d.day.isAfter(day)).firstOrNull;
  final cut = later?.start ?? text.length;
  final before = text.substring(0, cut).trimRight();
  final after = text.substring(cut);
  return '${before.isEmpty ? journalTitle(monday) : before}\n\n'
      '${dayHeading(day)}\n\n'
      // An empty line stays between what is written and the next day.
      '${after.isEmpty ? '' : '\n\n$after'}';
}

/// Where writing goes on under [day]: the end of what it holds, or the empty
/// line under its heading. The end of the text when it has no heading.
int endOfDay(String text, DateTime monday, DateTime day) {
  final d = journalDays(text, monday).where((d) => d.day == day).firstOrNull;
  if (d == null) return text.length;
  final written = text.substring(d.body, d.end).trimRight();
  if (written.isNotEmpty) return d.body + written.length;
  return (d.body + 1).clamp(0, d.end);
}

/// [text] as it is written to the file: without the headings of days nothing
/// was written under, and with one line end at its end. Empty when only the
/// title is left, so a week with no entry has no file.
String journalFileText(String text, DateTime monday) {
  final out = StringBuffer();
  var at = 0;
  for (final d in journalDays(text, monday)) {
    out.write(text.substring(at, d.start));
    at = d.end;
    if (text.substring(d.body, d.end).trim().isNotEmpty) {
      out.write(text.substring(d.start, d.end));
    }
  }
  out.write(text.substring(at));
  final body = out.toString().trimRight();
  return body.isEmpty || body == journalTitle(monday) ? '' : '$body\n';
}
