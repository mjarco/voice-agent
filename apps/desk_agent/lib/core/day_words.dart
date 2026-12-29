/// The days of a week, from Monday.
const weekdays = [
  'poniedziałek',
  'wtorek',
  'środa',
  'czwartek',
  'piątek',
  'sobota',
  'niedziela',
];

const _months = [
  'stycznia',
  'lutego',
  'marca',
  'kwietnia',
  'maja',
  'czerwca',
  'lipca',
  'sierpnia',
  'września',
  'października',
  'listopada',
  'grudnia',
];

/// The day [days] after [d], by the calendar (not by 24 hours).
DateTime dayAfter(DateTime d, [int days = 1]) =>
    DateTime(d.year, d.month, d.day + days);

/// The Monday of [d]'s week.
DateTime mondayOf(DateTime d) => dayAfter(d, 1 - d.weekday);

/// "wtorek 29 grudnia", with "dziś", "jutro" or "wczoraj" before it.
String dayTitle(DateTime day, DateTime today) {
  final name = '${weekdays[day.weekday - 1]} ${dayMonth(day)}'
      '${day.year == today.year ? '' : ' ${day.year}'}';
  if (day == today) return 'dziś, $name';
  if (day == dayAfter(today)) return 'jutro, $name';
  if (day == dayAfter(today, -1)) return 'wczoraj, $name';
  return name;
}

/// "28 grudnia – 3 stycznia" for the week from [monday].
String weekTitle(DateTime monday) {
  final sunday = dayAfter(monday, 6);
  final from = monday.month == sunday.month
      ? '${monday.day}'
      : dayMonth(monday);
  return '$from – ${dayMonth(sunday)}';
}

/// "29 grudnia".
String dayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// "Poniedziałek …" at the start of a line.
String capitalised(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
