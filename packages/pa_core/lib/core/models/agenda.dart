import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/routine.dart';

/// `GET /agenda` of personal-agent: the routines due in the window, the ticks
/// made in it and the window's meetings (ADR-CORE-116 there retired the
/// action items).
class AgendaResponse {
  const AgendaResponse({
    required this.date,
    required this.granularity,
    required this.from,
    required this.to,
    required this.routineItems,
    this.tickedItems = const [],
    this.calendarItems = const [],
  });

  final String date;
  final String granularity;
  final String from;
  final String to;
  final List<AgendaRoutineItem> routineItems;

  /// The ticks made on the window's days, newest first: a ticked row leaves
  /// [routineItems] and stays visible here. Empty from a personal-agent that
  /// does not send them.
  final List<AgendaTickedItem> tickedItems;

  /// Meetings from personal-agent's calendar mirror (ADR-API-101 there);
  /// empty from a personal-agent that does not send them.
  final List<AgendaCalendarItem> calendarItems;

  factory AgendaResponse.fromMap(Map<String, dynamic> map) {
    return AgendaResponse(
      date: map['date'] as String,
      granularity: map['granularity'] as String,
      from: map['from'] as String,
      to: map['to'] as String,
      // A malformed row is dropped rather than losing the agenda with it.
      routineItems:
          (map['routine_items'] as List<dynamic>?)
              ?.map(AgendaRoutineItem.tryFromMap)
              .whereType<AgendaRoutineItem>()
              .toList() ??
          [],
      tickedItems:
          (map['ticked_items'] as List<dynamic>?)
              ?.map(AgendaTickedItem.tryFromMap)
              .whereType<AgendaTickedItem>()
              .toList() ??
          [],
      calendarItems:
          (map['calendar_items'] as List<dynamic>?)
              ?.map(AgendaCalendarItem.tryFromMap)
              .whereType<AgendaCalendarItem>()
              .toList() ??
          [],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'date': date,
      'granularity': granularity,
      'from': from,
      'to': to,
      'routine_items': routineItems.map((i) => i.toMap()).toList(),
      'ticked_items': tickedItems.map((i) => i.toMap()).toList(),
      'calendar_items': calendarItems.map((i) => i.toMap()).toList(),
    };
  }
}

/// `GET /agenda/days` of personal-agent (ADR-API-162 there): the owner's days
/// one by one, each as `GET /agenda` gives one day. Nothing is overdue on a
/// day ahead, and the meetings that are over stay.
class AgendaDays {
  const AgendaDays({required this.today, required this.days});

  /// The owner's day now, `YYYY-MM-DD`.
  final String today;
  final List<AgendaResponse> days;

  factory AgendaDays.fromMap(Map<String, dynamic> map) => AgendaDays(
        today: map['today'] as String,
        days: [
          for (final d in map['days'] as List<dynamic>)
            AgendaResponse.fromMap(d as Map<String, dynamic>),
        ],
      );
}

/// A routine due in the agenda's window: a recurring routine's day or a
/// one-off during (and, overdue, after) its window. A row is never ticked
/// off yet: a tick takes it off the agenda.
class AgendaRoutineItem {
  const AgendaRoutineItem({
    required this.routineId,
    required this.routineName,
    required this.kind,
    required this.scheduledFor,
    this.dueWindow,
    this.startTime,
    required this.overdue,
    this.steps = const [],
    this.matterId,
    this.matterTitle,
    this.moved,
    this.nature,
    Lateness? late,
    this.isTriage = false,
    this.everyDay = false,
  }) : late = late ?? (overdue ? Lateness.plain : Lateness.none);

  final String routineId;
  final String routineName;

  /// Recurring or one-off; a someday routine is never on the agenda.
  final RoutineKind kind;

  /// The day the row is for: a recurring routine's day, a one-off's due day.
  final String scheduledFor;

  /// A one-off's window; null for a recurring routine.
  final TimeWindow? dueWindow;
  final String? startTime;
  final bool overdue;

  /// The routine's steps, sent as `templates`.
  final List<RoutineStep> steps;

  /// The matter the routine is joined to (personal-agent's ADR-API-126), or
  /// null with none or from an older server, as on [Routine].
  final String? matterId;
  final String? matterTitle;

  /// Its last move of the past week; null when nothing moved. It does not
  /// change [overdue].
  final Moved? moved;

  /// What kind of thing it is and how much it matters; null while not known,
  /// or from an older server.
  final Nature? nature;

  /// How the passed date reads; an idea is never late.
  final Lateness late;

  /// PA's own commitment to talk something through; it has no kind.
  final bool isTriage;

  /// It occurs on each of the next seven days; only [AgendaDays] says so.
  final bool everyDay;

  bool get isOneOff => kind == RoutineKind.oneOff;

  /// [fromMap], or null when the row lacks its routine, name or day.
  static AgendaRoutineItem? tryFromMap(dynamic e) {
    if (e is! Map<String, dynamic>) return null;
    if (e['routine_id'] is! String ||
        e['routine_name'] is! String ||
        e['scheduled_for'] is! String) {
      return null;
    }
    return AgendaRoutineItem.fromMap(e);
  }

  /// An unknown or missing `kind` reads from the fields: a row with a window
  /// is a one-off, any other recurring.
  factory AgendaRoutineItem.fromMap(Map<String, dynamic> map) {
    final window = TimeWindow.tryParse(map['due_window']);
    final kind = switch (RoutineKind.tryParse(map['kind'])) {
      RoutineKind.oneOff => RoutineKind.oneOff,
      RoutineKind.recurring => RoutineKind.recurring,
      _ => window != null ? RoutineKind.oneOff : RoutineKind.recurring,
    };
    final start = map['start_time'];
    final matter = map['matter'];
    final matterId = matter is Map<String, dynamic> ? matter['id'] : null;
    final matterTitle = matter is Map<String, dynamic> ? matter['title'] : null;
    return AgendaRoutineItem(
      routineId: map['routine_id'] as String,
      routineName: map['routine_name'] as String,
      kind: kind,
      scheduledFor: map['scheduled_for'] as String,
      dueWindow: kind == RoutineKind.oneOff ? window ?? TimeWindow.day : null,
      startTime: start is String && start.isNotEmpty ? start : null,
      overdue: map['overdue'] == true,
      steps: RoutineStep.listFrom(map['templates']),
      matterId: matterId is String && matterId.isNotEmpty ? matterId : null,
      matterTitle: matterTitle is String ? matterTitle : null,
      moved: Moved.tryFromMap(map['moved']),
      nature: Nature.tryFromMap(map['nature']),
      late: Lateness.of(overdue: map['overdue'] == true, tone: map['tone']),
      isTriage: map['triage'] == true,
      everyDay: map['every_day'] == true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'routine_id': routineId,
      'routine_name': routineName,
      'kind': kind.toJson(),
      'scheduled_for': scheduledFor,
      'due_window': dueWindow?.toJson() ?? '',
      'start_time': startTime,
      'overdue': overdue,
      'templates': steps.map((t) => t.toMap()).toList(),
      if (matterId != null)
        'matter': {'id': matterId, 'title': matterTitle ?? ''},
      if (moved != null) 'moved': moved!.toMap(),
      if (nature != null) 'nature': nature!.toMap(),
      if (overdue && late.tone != null) 'tone': late.tone,
      if (isTriage) 'triage': true,
      if (everyDay) 'every_day': true,
    };
  }
}

/// A tick made in the agenda's window: a routine done or skipped, possibly for
/// an earlier day (an overdue day, a one-off's due day). Undone with
/// `DELETE /routines/{id}/resolve?scheduled_for=`.
class AgendaTickedItem {
  const AgendaTickedItem({
    required this.routineId,
    required this.routineName,
    required this.kind,
    required this.scheduledFor,
    required this.status,
    required this.tickedAt,
  });

  final String routineId;
  final String routineName;

  /// The routine's kind now; null when this app does not know it.
  final RoutineKind? kind;

  /// The day the tick is for.
  final String scheduledFor;

  /// Done or skipped.
  final OccurrenceStatus status;

  /// When the tick was made, RFC 3339 in the owner's zone.
  final String tickedAt;

  /// The hour of the tick, `HH:MM`, or null when [tickedAt] has none.
  String? get time =>
      _instant.hasMatch(tickedAt) ? tickedAt.substring(11, 16) : null;

  static final _instant = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}');

  /// [fromMap], or null when the row lacks its routine, name or day, or is
  /// neither done nor skipped: a row that cannot be shown or undone.
  static AgendaTickedItem? tryFromMap(dynamic e) {
    if (e is! Map<String, dynamic>) return null;
    if (e['routine_id'] is! String ||
        e['routine_name'] is! String ||
        e['scheduled_for'] is! String) {
      return null;
    }
    final item = AgendaTickedItem.fromMap(e);
    return item.status == OccurrenceStatus.pending ? null : item;
  }

  factory AgendaTickedItem.fromMap(Map<String, dynamic> map) {
    final at = map['ticked_at'];
    return AgendaTickedItem(
      routineId: map['routine_id'] as String,
      routineName: map['routine_name'] as String,
      kind: RoutineKind.tryParse(map['kind']),
      scheduledFor: map['scheduled_for'] as String,
      status: OccurrenceStatus.fromString(map['status']),
      tickedAt: at is String ? at : '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'routine_id': routineId,
      'routine_name': routineName,
      'kind': kind?.toJson(),
      'scheduled_for': scheduledFor,
      'status': status.toJson(),
      'ticked_at': tickedAt,
    };
  }
}

/// A meeting of the agenda: shown, never ticked off. A timed one has RFC 3339
/// [start]/[end] in the owner's zone; an all-day one has dates, [end] being
/// its last day.
class AgendaCalendarItem {
  const AgendaCalendarItem({
    required this.calendar,
    required this.uid,
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
  });

  /// The calendar's label: PRIV, CORP, FAMI.
  final String calendar;
  final String uid;
  final String title;
  final String start;
  final String end;
  final bool allDay;

  /// The line under the title on day [day] (YYYY-MM-DD): the hours, "all day",
  /// or the days a meeting spans when it does not start and end on [day].
  String when(String day) {
    final firstDay = start.substring(0, 10);
    final lastDay = end.substring(0, 10);
    if (allDay) {
      return firstDay == lastDay ? 'all day' : '$firstDay – $lastDay';
    }
    final from = start.substring(11, 16);
    final to = end.substring(11, 16);
    final ends = DateTime.parse(lastDay);
    final endsNextMidnight =
        to == '00:00' && ends.difference(DateTime.parse(firstDay)).inDays == 1;
    if (firstDay == day && (lastDay == day || endsNextMidnight)) {
      return '$from–$to';
    }
    return '$firstDay $from – $lastDay $to';
  }

  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _instant = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}');

  /// [fromMap] for an item of the response, or null when it lacks a field
  /// [when] reads or its times do not have the contract's shape.
  static AgendaCalendarItem? tryFromMap(dynamic e) {
    if (e is! Map<String, dynamic>) return null;
    final allDay = e['all_day'] ?? false;
    final shape = allDay == true ? _date : _instant;
    final start = e['start'], end = e['end'];
    if (e['calendar'] is! String ||
        e['uid'] is! String ||
        e['title'] is! String ||
        allDay is! bool ||
        start is! String ||
        end is! String ||
        !shape.hasMatch(start) ||
        !shape.hasMatch(end)) {
      return null;
    }
    return AgendaCalendarItem.fromMap(e);
  }

  factory AgendaCalendarItem.fromMap(Map<String, dynamic> map) {
    return AgendaCalendarItem(
      calendar: map['calendar'] as String,
      uid: map['uid'] as String,
      title: map['title'] as String,
      start: map['start'] as String,
      end: map['end'] as String,
      allDay: map['all_day'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'calendar': calendar,
      'uid': uid,
      'title': title,
      'start': start,
      'end': end,
      'all_day': allDay,
    };
  }
}
