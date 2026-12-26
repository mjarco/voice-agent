import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/routine.dart';

// The Polish words of a matter's page, as the phone says them
// (apps/voice_agent's matter_detail_screen.dart and matter_tasks_notifier.dart;
// an app cannot import the other, so they are kept here as A10 kept the
// routine words).

/// The matter's state as a sentence: "W toku · ostatnio wczoraj". An active
/// matter is "w toku" with an activity in the last 7 days.
String statusLine(MatterSummary m, DateTime now) {
  final last = m.lastActivity;
  final recent = last != null && now.difference(last).inDays < 7;
  final status = switch (m.status) {
    MatterStatus.active => recent ? 'W toku' : 'Aktywna',
    MatterStatus.waiting => 'Czeka',
    MatterStatus.paused => 'Wstrzymana',
    // Why, when PA says (A27): a mini matter closes with the one above it,
    // or when its last task is done.
    MatterStatus.closed => switch (m.closedReason) {
      'parent' => 'Zamknięta razem ze sprawą wyżej',
      'last_task' => 'Zamknięta: ostatnie zadanie zrobione',
      _ => 'Zamknięta',
    },
    MatterStatus.proposed => 'Do przejrzenia',
    MatterStatus.unknown => 'Sprawa',
  };
  return [
    status,
    if (last != null) 'ostatnio ${relativeDay(last, '', now)}',
    if (m.standingStill) 'stoi',
  ].join(' · ');
}

/// A day as the owner says it: dziś, wczoraj, "3 dni temu" within a week,
/// otherwise "12.11". [fallback] is the server's `YYYY-MM-DD` when [at] is
/// unknown.
String relativeDay(DateTime? at, String fallback, DateTime now) {
  DateTime? day = at?.toLocal();
  day ??= DateTime.tryParse(fallback);
  if (day == null) return '';
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(day.year, day.month, day.day);
  final ago = today.difference(d).inDays;
  if (ago <= 0) return 'dziś';
  if (ago == 1) return 'wczoraj';
  if (ago < 7) return '$ago dni temu';
  return '${_two(d.day)}.${_two(d.month)}';
}

/// An entry as a sentence of the story; the server's English markers of a
/// link or a tick are said in Polish.
String storyText(MatterEntry e) {
  String polish(String t) => t
      .replaceFirst(RegExp(r'^routine: '), 'zadanie: ')
      .replaceFirst(RegExp(r'^pin: '), 'pinezka: ')
      .replaceFirst(RegExp(r'^mini matter: '), 'mini sprawa: ');
  // "Dołączone zadanie", but "Dołączona pinezka", "Dołączona mini sprawa".
  String joined(String verb, String t) {
    final feminine = t.startsWith('pin: ') || t.startsWith('mini matter: ');
    return '$verb${feminine ? 'a' : 'e'} ${polish(t)}';
  }

  final status = MatterStatus.fromJson(e.text);
  return switch (e.kind) {
    MatterEntryKind.note => e.text,
    MatterEntryKind.opened =>
      e.text.isEmpty ? 'Założona' : 'Założona: ${e.text}',
    MatterEntryKind.nextStep =>
      e.text.isEmpty ? 'Bez następnego kroku' : 'Następny krok: ${e.text}',
    MatterEntryKind.waitingFor =>
      e.text.isEmpty ? 'Już na nic nie czeka' : 'Czeka na: ${e.text}',
    MatterEntryKind.status =>
      'Status: ${status == MatterStatus.unknown ? e.text : status.label}',
    MatterEntryKind.joined => joined('Dołączon', e.text),
    MatterEntryKind.left => joined('Odłączon', e.text),
    MatterEntryKind.tick =>
      e.text
          .replaceFirst(RegExp(r'^done: '), '✓ ')
          .replaceFirst(RegExp(r'^skipped: '), 'pominięte: ')
          .replaceFirst(RegExp(r' \(\d{4}-\d{2}-\d{2}\)$'), ''),
    MatterEntryKind.progress => 'Ruszone: ${e.text}',
    MatterEntryKind.unknown => e.text,
  };
}

/// A conversation's joining and leaving are told by the conversation's own
/// line of the story.
bool isConversationBookkeeping(MatterEntry e) =>
    (e.kind == MatterEntryKind.joined || e.kind == MatterEntryKind.left) &&
    e.text.startsWith('conversation');

/// One task of a matter's agenda: when it is due in words, whether it is
/// overdue, and the day a tick is for.
class MatterTask {
  const MatterTask({
    required this.routine,
    required this.when,
    required this.overdue,
    required this.canTick,
    this.scheduledFor,
  });

  final Routine routine;

  /// "pon 17.11", "od 10.11", "kiedyś", "cyklicznie · pon 17.11".
  final String when;
  final bool overdue;

  /// How that reads for its kind: an idea is never late.
  Lateness get late =>
      Lateness.ofNature(overdue: overdue, nature: routine.nature);

  /// It can be ticked off now: a one-off or someday task, or a recurring one
  /// due today or before.
  final bool canTick;

  /// The day a recurring routine's tick is for; null for the others.
  final String? scheduledFor;

  String get id => routine.id;

  static const _weekdays = ['pon', 'wt', 'śr', 'czw', 'pt', 'sob', 'niedz'];

  static String _short(DateTime d) => '${_two(d.day)}.${_two(d.month)}';

  static MatterTask of(Routine r, DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    final next = r.nextDue == null ? null : DateTime.tryParse(r.nextDue!);
    if (r.isRecurring) {
      final due = next != null && !next.isAfter(day);
      return MatterTask(
        routine: r,
        when: next == null
            ? 'cyklicznie'
            : 'cyklicznie · ${_weekdays[next.weekday - 1]} ${_short(next)}',
        overdue: next != null && next.isBefore(day),
        canTick: due,
        scheduledFor: due ? r.nextDue : null,
      );
    }
    if (next == null) {
      return MatterTask(
        routine: r,
        when: 'kiedyś',
        overdue: false,
        canTick: true,
      );
    }
    if (next.isBefore(day)) {
      return MatterTask(
        routine: r,
        when: 'od ${_short(next)}',
        overdue: true,
        canTick: true,
      );
    }
    final when = next == day
        ? 'dziś'
        : next == day.add(const Duration(days: 1))
        ? 'jutro'
        : '${_weekdays[next.weekday - 1]} ${_short(next)}';
    return MatterTask(routine: r, when: when, overdue: false, canTick: true);
  }

  /// Overdue first, then by day, someday last.
  static int compare(MatterTask a, MatterTask b) {
    if (a.late.isLate != b.late.isLate) return a.late.isLate ? -1 : 1;
    final da = a.routine.nextDue, db = b.routine.nextDue;
    if (da == null && db == null) {
      return a.routine.name.compareTo(b.routine.name);
    }
    if (da == null) return 1;
    if (db == null) return -1;
    return da.compareTo(db);
  }
}

String _two(int n) => n.toString().padLeft(2, '0');
