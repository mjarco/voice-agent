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

  /// The same step as [stored], as it was sent: its id and, while the recipe
  /// is still the one sent, the recipe's name.
  void adopt(StepField stored) {
    id = stored.id;
    if (recipeId != stored.recipeId) return;
    recipeName = stored.recipeName;
    named = stored.named;
    namedId = stored.namedId;
    _namedIn = stored._namedIn;
  }

  /// All of [stored]; the text is left alone, and the cursor with it, when it
  /// says the same.
  void copy(StepField stored) {
    recipeId = stored.recipeId;
    adopt(stored);
    if (written != stored.written) text.text = stored.text.text;
  }

  /// The text as it is sent.
  String get written => text.text.trim();

  bool same(StepField other) =>
      written == other.written && recipeId == other.recipeId;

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

/// What the owner can change of a routine apart from the rest.
enum RoutinePart { name, description, term, lastDay, missed, time, steps }

/// What a save sent, to tell what was written since.
typedef RoutineSent = ({
  Map<RoutinePart, String> values,
  List<(StepField, String)> steps,
});

/// What the owner is writing of a routine or a task: every field of the form,
/// used by the form of a new one and by the page of one that exists (Z8 D2).
///
/// On the page it holds [base], the routine as last read or saved, and merges
/// a newer one into the fields part by part: a part the owner changed stays,
/// any other takes what is new (a step ticked, the chat's edit). So the
/// difference from [base] is always the owner's own change, and a save sends
/// only that (Z8 D4).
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

  /// The routine the fields are compared with; null for a new one.
  Routine? get base => _base;
  Routine? _base;
  Map<RoutinePart, String>? _clean;

  /// Something differs from [base], or in a new one from [begin].
  bool get dirty => _edited.isNotEmpty;

  /// Takes the fields as they are for the start of a new one.
  void begin() => _clean = _values;

  /// The parts the owner changed: one taken back is no change.
  Set<RoutinePart> get _edited {
    final clean = _clean;
    if (clean == null) return const {};
    return _differing(clean);
  }

  Set<RoutinePart> _differing(Map<RoutinePart, String> from) {
    final now = _values;
    return {
      for (final p in RoutinePart.values)
        if (now[p] != from[p]) p,
    };
  }

  /// Every part as it would be sent, as a text to compare.
  Map<RoutinePart, String> get _values {
    final recurring = type == RoutineKind.recurring;
    return {
      RoutinePart.name: name.text.trim(),
      RoutinePart.description: _about,
      RoutinePart.term: [
        type.name,
        ...switch (type) {
          RoutineKind.recurring => [
            schedule?.name ?? '$unknownRRule',
            if (schedule == RoutineScheduleKind.weekdays ||
                schedule == RoutineScheduleKind.weeks)
              routineWeekdays.where(days.contains).join(','),
            if (schedule == RoutineScheduleKind.weeks) interval.text.trim(),
            if (schedule == RoutineScheduleKind.monthly) monthday.text.trim(),
          ],
          RoutineKind.oneOff => ['$dueOn', dueWindow.name],
          RoutineKind.someday => const <String>[],
        },
      ].join(' '),
      RoutinePart.lastDay: recurring ? '$lastDay' : '',
      RoutinePart.missed: recurring ? missed.name : '',
      RoutinePart.time: '$time',
      RoutinePart.steps: [
        for (final s in _written) ...[s.written, '${s.recipeId}'],
      ].join('\u0000'),
    };
  }

  /// The description as personal-agent keeps it.
  String get _about =>
      description.text.trimRight().replaceFirst(RegExp(r'^\n+'), '');

  /// The steps with a text; an empty row is not one yet.
  Iterable<StepField> get _written => steps.where((s) => s.written.isNotEmpty);

  /// Takes [r] as read: the owner's changes stay.
  void take(Routine r, DateTime today) => _merge(r, today, keep: _edited);

  /// What is sent now, for [saved].
  RoutineSent get sending =>
      (values: _values, steps: [for (final s in _written) (s, s.written)]);

  /// Takes what the save of [sent] stored: what was written since stays.
  void saved(Routine r, DateTime today, {required RoutineSent sent}) {
    final stored = [for (final s in r.steps) StepField.of(s)];
    // The steps come back in the order sent: the new ones have ids now.
    if (stored.length == sent.steps.length) {
      for (final (i, (field, text)) in sent.steps.indexed) {
        if (stored[i].written == text) field.adopt(stored[i]);
      }
    }
    for (final s in stored) {
      s.dispose();
    }
    _merge(
      r,
      today,
      keep: _differing(sent.values),
      known: {for (final (field, _) in sent.steps) ?field.id},
    );
  }

  /// Drops what the owner wrote.
  void reset(Routine r, DateTime today) {
    for (final s in steps.where((s) => s.written.isEmpty).toList()) {
      steps.remove(s);
      s.dispose();
    }
    _merge(r, today, keep: const {});
  }

  /// Fills the parts not in [keep] from [r]. [known] are the ids of steps the
  /// owner had, so one of them missing here was removed by the owner.
  void _merge(
    Routine r,
    DateTime today, {
    required Set<RoutinePart> keep,
    Set<String> known = const {},
  }) {
    final next = RoutineDraft().._load(r, today);
    void write(TextEditingController to, String text, String was) {
      if (was != text.trim()) to.text = text;
    }

    if (!keep.contains(RoutinePart.name)) {
      write(name, next.name.text, name.text.trim());
    }
    if (!keep.contains(RoutinePart.description) && _about != next._about) {
      description.text = next.description.text;
    }
    if (!keep.contains(RoutinePart.term)) {
      type = next.type;
      schedule = next.schedule;
      unknownRRule = next.unknownRRule;
      days
        ..clear()
        ..addAll(next.days);
      write(interval, next.interval.text, interval.text.trim());
      write(monthday, next.monthday.text, monthday.text.trim());
      dueOn = next.dueOn;
      dueWindow = next.dueWindow;
    }
    if (!keep.contains(RoutinePart.lastDay)) lastDay = next.lastDay;
    if (!keep.contains(RoutinePart.missed)) {
      missed = next.missed;
      missedTouched = next.missedTouched;
    }
    if (!keep.contains(RoutinePart.time)) time = next.time;
    _mergeSteps(next, edited: keep.contains(RoutinePart.steps), known: known);
    _base = r;
    _clean = next._values;
    next.dispose();
  }

  void _mergeSteps(
    RoutineDraft next, {
    required bool edited,
    required Set<String> known,
  }) {
    final had = {
      for (final s in _base?.steps ?? const <RoutineStep>[])
        if (s.id != null) s.id!: StepField.of(s),
    };
    final stored = {for (final s in next.steps) ?s.id: s};
    if (edited) {
      for (final f in steps.toList()) {
        final was = had[f.id];
        final now = stored[f.id];
        if (f.id == null || was == null) continue;
        if (now != null) {
          if (f.same(was)) f.copy(now);
        } else if (f.same(was)) {
          // Removed elsewhere, and not touched here.
          steps.remove(f);
          f.dispose();
        } else {
          f.id = null;
        }
      }
      // Added elsewhere: after the last one written.
      final here = {for (final f in steps) ?f.id};
      for (final s in next.steps) {
        if (s.id == null ||
            had.containsKey(s.id) ||
            known.contains(s.id) ||
            here.contains(s.id)) {
          continue;
        }
        final at = steps.lastIndexWhere((f) => f.written.isNotEmpty);
        steps.insert(at + 1, StepField()..copy(s));
      }
    } else {
      final left = _written.toList();
      final empty = steps.where((s) => s.written.isEmpty).toList();
      final now = <StepField>[];
      for (final s in next.steps) {
        final at = left.indexWhere(
          (f) => f.id == null ? f.written == s.written : f.id == s.id,
        );
        now.add((at < 0 ? StepField() : left.removeAt(at))..copy(s));
      }
      for (final f in left) {
        f.dispose();
      }
      steps
        ..clear()
        ..addAll(now)
        ..addAll(empty);
    }
    for (final s in had.values) {
      s.dispose();
    }
  }

  void _load(Routine r, DateTime today) {
    name.text = r.name;
    description.text = r.description ?? '';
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
    steps.addAll(r.steps.map(StepField.of));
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
    // A term the owner left alone is not judged again (Z8 D4): the form may
    // not know its rule, and its last day may have no occurrence before it.
    final base = _base;
    final edited = _edited;
    if (base != null &&
        base.isRecurring &&
        !edited.contains(RoutinePart.term) &&
        !edited.contains(RoutinePart.lastDay)) {
      return (
        RoutineInput(
          name: named,
          description: about,
          term: RecurringTerm(base.rrule),
          startTime: startTime,
          lastDay: lastDay == null ? null : formatRoutineDay(lastDay!),
          missed: missed,
          steps: texts,
          stepInputs: stepInputs,
        ),
        null,
      );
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
