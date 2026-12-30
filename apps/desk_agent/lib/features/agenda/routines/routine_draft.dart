import 'package:flutter/material.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

/// One step in the form: what it was, so its ticks stay with it, and its
/// recipe.
class StepField {
  StepField({
    String text = '',
    this.id,
    this.recipeId,
    this.recipeName,
    this.named,
    this.namedId,
  }) : text = TextEditingController(text: text),
       _namedIn = text;

  factory StepField.of(RoutineStep s) {
    final set = s.recipeId != null && s.recipeId == s.recipe?.id;
    return StepField(
      text: s.text,
      id: s.id,
      recipeId: s.recipeId,
      recipeName: set ? s.recipe!.name : null,
      named: set ? null : s.recipe?.name,
      namedId: set ? null : s.recipe?.id,
    );
  }

  final TextEditingController text;

  /// Null for one personal-agent has not stored yet.
  String? id;

  /// The recipe set on the step and its name, null when it is gone.
  String? recipeId;
  String? recipeName;

  /// The recipe named in the text [_namedIn], with none set: it opens by
  /// itself, so taking a set one off leaves it.
  String? named;
  String? namedId;
  String _namedIn;

  String? get recipeLine => recipeId != null
      ? 'Przepis: ${recipeName ?? 'już go nie ma'}'
      : named != null && text.text == _namedIn
      ? 'Przepis z nazwy: $named'
      : null;

  void unlink() {
    final name = recipeName;
    if (name != null && text.text.toLowerCase().contains(name.toLowerCase())) {
      named = name;
      namedId = recipeId;
      _namedIn = text.text;
    }
    recipeId = null;
    recipeName = null;
  }

  /// The same step as [stored]: its id and the names of its recipe.
  void adopt(StepField stored) {
    id = stored.id;
    recipeName = stored.recipeName;
    named = stored.named;
    namedId = stored.namedId;
    _namedIn = stored._namedIn;
  }

  /// The recipe this step opens, by the set one or its text; null with none,
  /// or when the set one is gone.
  StepRecipe? get recipe => recipeId != null
      ? (recipeName == null ? null : (id: recipeId!, name: recipeName!))
      : named != null && namedId != null && text.text == _namedIn
      ? (id: namedId!, name: named!)
      : null;

  final focus = FocusNode();

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

/// What the owner is writing of a routine or a task: every field of the form,
/// used by the form of a new one and by the page of one that exists (Z8 D2).
///
/// On the page it holds [base], the routine it was filled from, so a save
/// sends only what the owner changed, and a routine read again meanwhile (a
/// step ticked, the chat's edit) does not take the owner's text away.
class RoutineDraft {
  final name = TextEditingController();
  final description = TextEditingController();
  final interval = TextEditingController(text: '2');
  final monthday = TextEditingController();
  final List<StepField> steps = [];

  RoutineKind type = RoutineKind.recurring;
  String? unknownRRule;
  RoutineScheduleKind? schedule = RoutineScheduleKind.daily;
  final Set<String> days = {};
  DateTime? dueOn;
  TimeWindow dueWindow = TimeWindow.day;
  TimeOfDay? time;
  DateTime? lastDay;
  RoutineMissed missed = RoutineMissed.lapses;
  bool missedTouched = false;

  /// The field the last [input] refused.
  RoutineFormField? invalid;

  /// The routine it was filled from; null for a new one.
  Routine? get base => _base;
  Routine? _base;

  /// Grows when the fields are filled anew: a menu that keeps its own choice
  /// (the schedule's) is built again by it.
  int get filled => _filled;
  int _filled = 0;
  String _clean = '';

  /// Something differs from [base].
  bool get dirty => _base != null && values != _clean;

  /// All the owner can change, as one text to compare: a change taken back
  /// is no change.
  String get values => [
    name.text,
    description.text,
    type.name,
    ...switch (type) {
      RoutineKind.recurring => [
        '${schedule?.name}',
        if (schedule == null) '$unknownRRule',
        if (schedule == RoutineScheduleKind.weekdays ||
            schedule == RoutineScheduleKind.weeks)
          routineWeekdays.where(days.contains).join(','),
        if (schedule == RoutineScheduleKind.weeks) interval.text,
        if (schedule == RoutineScheduleKind.monthly) monthday.text,
        '$lastDay',
        missed.name,
      ],
      RoutineKind.oneOff => ['$dueOn', dueWindow.name],
      RoutineKind.someday => const <String>[],
    },
    '$time',
    for (final s in _written) ...[s.text.text, '${s.recipeId}'],
  ].join('\u0000');

  /// The steps with a text; an empty row is not one yet.
  Iterable<StepField> get _written =>
      steps.where((s) => s.text.text.trim().isNotEmpty);

  /// Takes [r] as read or saved: what the owner wrote stays while [dirty],
  /// and the cursor stays where it is when nothing in [r] is new.
  void take(Routine r, DateTime today) {
    if (dirty) return;
    _set(r, today);
  }

  /// Takes what the save of [sent] (its [values]) stored: what was written
  /// since the save began stays, as a change of [r].
  void saved(Routine r, DateTime today, {required String sent}) {
    if (values == sent) {
      _set(r, today);
      return;
    }
    final stored = RoutineDraft().._load(r, today);
    _base = r;
    _clean = stored.values;
    stored.dispose();
  }

  /// Drops what the owner wrote.
  void reset(Routine r, DateTime today) => _set(r, today);

  void _set(Routine r, DateTime today) {
    final next = RoutineDraft().._load(r, today);
    if (_base != null && next.values == values) {
      for (final (i, s) in _written.indexed) {
        s.adopt(next.steps[i]);
      }
      next.dispose();
    } else {
      next.dispose();
      _load(r, today);
    }
    _base = r;
    _clean = values;
    invalid = null;
  }

  void _load(Routine r, DateTime today) {
    _filled++;
    if (name.text != r.name) name.text = r.name;
    final about = r.description ?? '';
    if (description.text != about) description.text = about;
    type = r.kind;
    dueOn = parseRoutineDay(r.dueOn);
    dueWindow = r.dueWindow ?? TimeWindow.day;
    final rule = RoutineSchedule.parse(r.rrule);
    if (!r.isRecurring) {
      schedule = RoutineScheduleKind.daily;
    } else if (rule == null) {
      schedule = null;
      unknownRRule = r.rrule;
    } else {
      schedule = rule.kind;
      days
        ..clear()
        ..addAll(rule.days);
      if (rule.kind == RoutineScheduleKind.weeks) {
        interval.text = '${rule.interval}';
      }
      if (rule.monthday != null) monthday.text = '${rule.monthday}';
    }
    time = _parseTime(r.startTime);
    // A last day already past (an ended routine) is not offered again.
    final last = r.isRecurring ? parseRoutineDay(r.lastDay) : null;
    lastDay = last != null && !last.isBefore(today) ? last : null;
    if (r.isRecurring) {
      missed = r.missed;
      missedTouched = true;
    }
    for (final s in steps) {
      s.dispose();
    }
    steps
      ..clear()
      ..addAll(r.steps.map(StepField.of));
  }

  void dispose() {
    name.dispose();
    description.dispose();
    interval.dispose();
    monthday.dispose();
    for (final s in steps) {
      s.dispose();
    }
  }

  void setSchedule(RoutineScheduleKind? kind) {
    schedule = kind;
    unknownRRule = null;
    // A monthly routine waits, any other lapses, until the owner chooses.
    if (!missedTouched && kind != null) {
      missed = kind == RoutineScheduleKind.monthly
          ? RoutineMissed.waits
          : RoutineMissed.lapses;
    }
  }

  static TimeOfDay? _parseTime(String? hhmm) {
    final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(hhmm ?? '');
    if (m == null) return null;
    return TimeOfDay(hour: int.parse(m[1]!), minute: int.parse(m[2]!));
  }

  (RoutineInput?, String?) _refuse(RoutineFormField field, String message) {
    invalid = field;
    return (null, message);
  }

  /// The form as a [RoutineInput], or what to fix.
  (RoutineInput?, String?) input(DateTime today) {
    invalid = null;
    final named = name.text.trim();
    if (named.isEmpty) return _refuse(RoutineFormField.name, 'Podaj nazwę.');
    // As personal-agent keeps it, so the same text is no change.
    final about = description.text.trimRight().replaceFirst(
      RegExp(r'^\n+'),
      '',
    );
    final startTime = time == null ? null : hhmm(time!);
    final stepInputs = [
      for (final s in steps)
        if (s.text.text.trim().isNotEmpty)
          RoutineStepInput(
            id: s.id,
            text: s.text.text.trim(),
            recipeId: s.recipeId,
          ),
    ];
    final texts = [for (final s in stepInputs) s.text];
    switch (type) {
      case RoutineKind.oneOff:
        final due = dueOn;
        if (due == null) {
          return _refuse(RoutineFormField.dueOn, 'Wybierz dzień.');
        }
        return (
          RoutineInput(
            name: named,
            description: about,
            term: OneOffTerm(formatRoutineDay(due), dueWindow),
            startTime: startTime,
            steps: texts,
            stepInputs: stepInputs,
          ),
          null,
        );
      case RoutineKind.someday:
        return (
          RoutineInput(
            name: named,
            description: about,
            term: const SomedayTerm(),
            startTime: startTime,
            steps: texts,
            stepInputs: stepInputs,
          ),
          null,
        );
      case RoutineKind.recurring:
        break;
    }
    final picked = schedule;
    if (picked == null) {
      return _refuse(RoutineFormField.schedule, 'Wybierz harmonogram.');
    }
    final on = routineWeekdays.where(days.contains).toList();
    RoutineSchedule rule;
    switch (picked) {
      case RoutineScheduleKind.daily:
        rule = const RoutineSchedule.daily();
      case RoutineScheduleKind.weekdays:
        if (on.isEmpty) {
          return _refuse(
            RoutineFormField.days,
            'Wybierz co najmniej jeden dzień tygodnia.',
          );
        }
        rule = RoutineSchedule.weekdays(on);
      case RoutineScheduleKind.weeks:
        if (on.isEmpty) {
          return _refuse(
            RoutineFormField.days,
            'Wybierz co najmniej jeden dzień tygodnia.',
          );
        }
        final n = int.tryParse(interval.text.trim());
        if (n == null || n < 2) {
          return _refuse(
            RoutineFormField.interval,
            '„Co N tygodni” potrzebuje N od 2 wzwyż.',
          );
        }
        rule = RoutineSchedule.weeks(on, n);
      case RoutineScheduleKind.monthly:
        final d = int.tryParse(monthday.text.trim());
        if (d == null || d < 1 || d > 31) {
          return _refuse(
            RoutineFormField.monthday,
            'Dzień miesiąca od 1 do 31.',
          );
        }
        rule = RoutineSchedule.monthly(d);
    }
    final from = today;
    final last = lastDay;
    if (last != null && last.isBefore(from)) {
      return _refuse(
        RoutineFormField.lastDay,
        'Ostatni dzień nie może być przed dziś.',
      );
    }
    if (last != null && !rule.occursBetween(from, last)) {
      return _refuse(
        RoutineFormField.lastDay,
        'Między ${formatRoutineDay(from)} a ostatnim dniem nie wypada żaden '
        'dzień tego harmonogramu. Przesuń ostatni dzień albo go usuń.',
      );
    }
    return (
      RoutineInput(
        name: named,
        description: about,
        term: RecurringTerm(rule.toRRule()),
        startTime: startTime,
        lastDay: last == null ? null : formatRoutineDay(last),
        missed: missed,
        steps: texts,
        stepInputs: stepInputs,
      ),
      null,
    );
  }
}

String hhmm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
