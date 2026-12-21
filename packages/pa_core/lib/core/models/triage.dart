/// A triage of a stuck matter, as personal-agent makes it (ADR-CORE-138 of
/// personal-agent): a commitment in one of two slots, talked through in the
/// matter's chat or postponed with a reason.
class Triage {
  const Triage({
    required this.id,
    required this.subjectKind,
    required this.subjectId,
    required this.title,
    required this.matterId,
    required this.routineId,
    required this.day,
    required this.slot,
    required this.picked,
    required this.stuckSince,
    required this.open,
  });

  final String id;

  /// `matter` or `task` (a late task in no matter).
  final String subjectKind;
  final String subjectId;
  final String title;

  /// The matter the talk is held in; empty for a loose task before its talk.
  final String matterId;

  /// The triage's commitment: how the agenda and Dziś find it.
  final String routineId;

  /// YYYY-MM-DD and HH:MM of the commitment.
  final String day;
  final String slot;

  /// `late_task`, `quiet_matter` or `loose_task`.
  final String picked;

  /// YYYY-MM-DD the subject stands since.
  final String stuckSince;
  final bool open;

  /// Whole days the subject stands, counted to [today].
  int daysStuck(DateTime today) {
    final since = DateTime.tryParse(stuckSince);
    if (since == null) return 0;
    final t = DateTime(today.year, today.month, today.day);
    return t.difference(DateTime(since.year, since.month, since.day)).inDays;
  }

  /// Why PA took it, in the owner's words.
  String why(DateTime today) {
    final days = daysStuck(today);
    return switch (picked) {
      'quiet_matter' => 'nic się nie dzieje od $days dni',
      _ => 'zadanie zaległe od $days dni',
    };
  }

  static Triage fromMap(Map<String, dynamic> m) => Triage(
    id: m['id'] as String? ?? '',
    subjectKind: m['subject_kind'] as String? ?? '',
    subjectId: m['subject_id'] as String? ?? '',
    title: m['title'] as String? ?? '',
    matterId: m['matter_id'] as String? ?? '',
    routineId: m['routine_id'] as String? ?? '',
    day: m['day'] as String? ?? '',
    slot: m['slot'] as String? ?? '',
    picked: m['picked'] as String? ?? '',
    stuckSince: m['stuck_since'] as String? ?? '',
    open: m['open'] as bool? ?? false,
  );
}

/// A reason a triage is put off; the names are personal-agent's.
enum TriageReason {
  noTime('no_time', 'Brak czasu'),
  noOccasion('no_occasion', 'Nie ma okazji'),
  waitingForSomeone('waiting_for_someone', 'Czekam na kogoś'),
  dontWant('dont_want', 'Nie chcę teraz'),
  other('other', 'Inny powód');

  const TriageReason(this.wire, this.label);

  final String wire;
  final String label;
}

/// The open triages by the id of their commitment.
typedef TriagesByRoutine = Map<String, Triage>;
