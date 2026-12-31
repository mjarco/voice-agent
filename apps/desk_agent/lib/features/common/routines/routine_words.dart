import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';

/// The routines' words in Polish, as the desk's sections speak (A10); the
/// phone's `describe` is in English.
const weekdayShort = {
  'MO': 'pn',
  'TU': 'wt',
  'WE': 'śr',
  'TH': 'cz',
  'FR': 'pt',
  'SA': 'sb',
  'SU': 'nd',
};

String describeSchedule(RoutineSchedule s) {
  final names = routineWeekdays
      .where(s.days.contains)
      .map((d) => weekdayShort[d])
      .join(', ');
  return switch (s.kind) {
    RoutineScheduleKind.daily => 'codziennie',
    RoutineScheduleKind.weekdays => names,
    RoutineScheduleKind.weeks => 'co ${s.interval} tyg.: $names',
    RoutineScheduleKind.monthly => '${s.monthday}. dnia miesiąca',
  };
}

String describeWindow(TimeWindow w, String dueOn) => switch (w) {
  TimeWindow.day => 'dnia $dueOn',
  TimeWindow.week => 'w ciągu tygodnia od $dueOn',
  TimeWindow.month => 'w ciągu miesiąca od $dueOn',
};

/// The routine's term in one line: the schedule, the hour, a start ahead and
/// the last day. [today] is `YYYY-MM-DD`.
String describeRoutinePl(Routine r, {required String today}) {
  final parts = <String>[
    switch (r.kind) {
      RoutineKind.recurring => switch (RoutineSchedule.parse(r.rrule)) {
        final s? => describeSchedule(s),
        null => r.rrule.isEmpty ? 'bez harmonogramu' : r.rrule,
      },
      RoutineKind.oneOff => describeWindow(
        r.dueWindow ?? TimeWindow.day,
        r.dueOn ?? '?',
      ),
      RoutineKind.someday => 'kiedyś',
    },
  ];
  if (r.startTime != null) parts.add('o ${r.startTime}');
  if (r.isRecurring &&
      r.activeSince != null &&
      r.activeSince!.compareTo(today) > 0) {
    parts.add('od ${r.activeSince}');
  }
  if (r.isRecurring && r.lastDay != null) {
    parts.add('${r.ended ? 'zakończona po' : 'do'} ${r.lastDay}');
  }
  return parts.join(' · ');
}

/// The badge of a routine that is no longer live, else null.
String? endBadgePl(Routine r) => switch (routineEndBadge(r)) {
  'archived' => 'w archiwum',
  'ended' => 'zakończona',
  'skipped' => 'pominięte',
  'done' => 'zrobione',
  _ => null,
};

String kindLabel(RoutineKind k) => switch (k) {
  RoutineKind.recurring => 'Powtarzana',
  RoutineKind.oneOff => 'Jednorazowa',
  RoutineKind.someday => 'Kiedyś',
};

/// A routine held because its matter is closed (`matter_closed`, A27): the
/// owner reopens the matter to bring it back.
const matterClosedLabel = 'sprawa zamknięta';

/// Its term in two or three words, for a tile: "dziś 11:30", "od 29.12",
/// "śr 30.12", "kiedyś"; and whether its day has passed.
({String line, bool passed}) shortTermPl(Routine r, DateTime today) {
  final day = DateTime.tryParse(r.nextDue ?? r.dueOn ?? '');
  if (day == null) {
    return (
      line: r.kind == RoutineKind.someday ? 'kiedyś' : 'bez dnia',
      passed: false,
    );
  }
  String two(int n) => n.toString().padLeft(2, '0');
  final date = '${two(day.day)}.${two(day.month)}';
  final away = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  // "In a week from the day" goes on after the day itself.
  final window = r.isRecurring ? null : r.dueWindow;
  final passed = away < 0 && (window == null || window == TimeWindow.day);
  final word = away < 0
      ? 'od $date'
      : switch (away) {
          0 => 'dziś',
          1 => 'jutro',
          _ => '${weekdayShort.values.elementAt(day.weekday - 1)} $date',
        };
  return (line: [word, if (!passed) ?r.startTime].join(' '), passed: passed);
}
