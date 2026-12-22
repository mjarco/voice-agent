// Days as the diet's pages write and name them: the phone's diet_days.dart,
// kept in the desk so the phone's file stays the phone's.

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDay(String s) {
  final p = s.split('-');
  if (p.length != 3) return DateTime.now();
  return DateTime(int.tryParse(p[0]) ?? 1970, int.tryParse(p[1]) ?? 1,
      int.tryParse(p[2]) ?? 1);
}

const _weekdays = ['pon', 'wt', 'śr', 'czw', 'pt', 'sob', 'ndz'];

/// "sob 14.11"; with [today], "Dziś, sob 14.11" and "Jutro, ndz 15.11".
String dayLabel(DateTime d, {DateTime? today}) {
  final short =
      '${_weekdays[d.weekday - 1]} ${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
  if (today == null) return short;
  final t = DateTime(today.year, today.month, today.day);
  final diff = DateTime(d.year, d.month, d.day).difference(t).inDays;
  if (diff == 0) return 'Dziś, $short';
  if (diff == 1) return 'Jutro, $short';
  if (diff == -1) return 'Wczoraj, $short';
  return short;
}

/// The next mealtime from [now], as the web UI's Plan proposes it: after
/// 21:00, tomorrow's breakfast.
(DateTime, String) nextMealtime(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final h = now.hour;
  if (h >= 21) return (today.add(const Duration(days: 1)), 'breakfast');
  final slot = h < 10
      ? 'breakfast'
      : h < 12
          ? 'second_breakfast'
          : h < 15
              ? 'lunch'
              : h < 17
                  ? 'snack'
                  : 'dinner';
  return (today, slot);
}
