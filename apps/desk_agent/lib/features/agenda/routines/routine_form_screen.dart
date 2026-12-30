import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/features/routines/domain/routine_form_state.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/features/agenda/routines/routine_form_controller.dart';
import 'package:desk_agent/features/agenda/routines/routine_words.dart';
import 'package:desk_agent/features/agenda/routines/routines_providers.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/diet/meal_dialogs.dart';
import 'package:desk_agent/core/nature/nature_providers.dart';
import 'package:desk_agent/core/text_limit.dart';
import 'package:pa_core/core/models/field_limits.dart';
import 'package:flutter/services.dart';

/// One step in the form: what it was, so its ticks stay with it, and its
/// recipe.
class _StepField {
  _StepField({
    String text = '',
    this.id,
    this.recipeId,
    this.recipeName,
    this.named,
  }) : text = TextEditingController(text: text),
       _namedIn = text;

  factory _StepField.of(RoutineStep s) {
    final set = s.recipeId != null && s.recipeId == s.recipe?.id;
    return _StepField(
      text: s.text,
      id: s.id,
      recipeId: s.recipeId,
      recipeName: set ? s.recipe!.name : null,
      named: set ? null : s.recipe?.name,
    );
  }

  final TextEditingController text;
  final String? id;

  /// The recipe set on the step and its name, null when it is gone.
  String? recipeId;
  String? recipeName;

  /// The recipe named in the text [_namedIn], with none set: it opens by
  /// itself, so taking a set one off leaves it.
  String? named;
  String _namedIn;

  String? get recipeLine => recipeId != null
      ? 'Przepis: ${recipeName ?? 'już go nie ma'}'
      : named != null && text.text == _namedIn
      ? 'Przepis z nazwy: $named'
      : null;

  void unlink() {
    final name = recipeName;
    if (name != null &&
        text.text.toLowerCase().contains(name.toLowerCase())) {
      named = name;
      _namedIn = text.text;
    }
    recipeId = null;
    recipeName = null;
  }

  final focus = FocusNode();

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

/// The form of a routine or task (A10): every field of the phone's and the
/// web's form — name; recurring / once / some day; the schedule (every day,
/// chosen weekdays, every N weeks, a day of the month) or the day and its
/// window; the hour; the last day; what happens to a missed day; the steps.
/// [editId] null makes a new one. Pops with the saved routine.
class RoutineFormScreen extends ConsumerStatefulWidget {
  const RoutineFormScreen({super.key, this.editId});

  final String? editId;

  @override
  ConsumerState<RoutineFormScreen> createState() => _RoutineFormScreenState();
}

class _RoutineFormScreenState extends ConsumerState<RoutineFormScreen> {
  final _name = TextEditingController();
  final _interval = TextEditingController(text: '2');
  final _monthday = TextEditingController();
  final List<_StepField> _steps = [];

  bool _filled = false;
  RoutineKind _type = RoutineKind.recurring;
  String? _unknownRRule;
  RoutineScheduleKind? _kind = RoutineScheduleKind.daily;
  final Set<String> _days = {};
  DateTime? _dueOn;
  TimeWindow _dueWindow = TimeWindow.day;
  TimeOfDay? _time;
  DateTime? _lastDay;
  RoutineMissed _missed = RoutineMissed.lapses;
  bool _missedTouched = false;
  /// The kind, importance and answers of a new one, said before it exists; an
  /// existing one is corrected on its page.
  Nature _nature = const Nature();

  /// Every answer typed, by key: another kind and back keeps them.
  final Map<String, String> _answers = {};
  String? _validation;
  RoutineFormField? _invalid;

  bool get _isEdit => widget.editId != null;

  DateTime get _today {
    final now = ref.read(routinesClockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  RoutineFormController get _controller =>
      ref.read(routineFormControllerProvider(widget.editId).notifier);

  @override
  void initState() {
    super.initState();
    if (!_isEdit) {
      _steps.add(_StepField());
      _filled = true;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _interval.dispose();
    _monthday.dispose();
    for (final c in _steps) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Routine r) {
    _filled = true;
    _name.text = r.name;
    _type = r.kind;
    _dueOn = parseRoutineDay(r.dueOn);
    _dueWindow = r.dueWindow ?? TimeWindow.day;
    final schedule = RoutineSchedule.parse(r.rrule);
    if (!r.isRecurring) {
      _kind = RoutineScheduleKind.daily;
    } else if (schedule == null) {
      _kind = null;
      _unknownRRule = r.rrule;
    } else {
      _kind = schedule.kind;
      _days
        ..clear()
        ..addAll(schedule.days);
      if (schedule.kind == RoutineScheduleKind.weeks) {
        _interval.text = '${schedule.interval}';
      }
      if (schedule.monthday != null) _monthday.text = '${schedule.monthday}';
    }
    _time = _parseTime(r.startTime);
    // A last day already past (an ended routine) is not offered again.
    final last = r.isRecurring ? parseRoutineDay(r.lastDay) : null;
    _lastDay = last != null && !last.isBefore(_today) ? last : null;
    if (r.isRecurring) {
      _missed = r.missed;
      _missedTouched = true;
    }
    _steps
      ..clear()
      ..addAll(r.steps.map(_StepField.of));
    if (_steps.isEmpty) _steps.add(_StepField());
  }

  static TimeOfDay? _parseTime(String? hhmm) {
    final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(hhmm ?? '');
    if (m == null) return null;
    return TimeOfDay(hour: int.parse(m[1]!), minute: int.parse(m[2]!));
  }

  static String _hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  void _touched(RoutineFormField field) {
    if (_invalid == field) _invalid = null;
    if (ref.read(routineFormControllerProvider(widget.editId)).errorField ==
        field) {
      _controller.clearErrorField();
    }
  }

  void _setKind(RoutineScheduleKind? kind) {
    setState(() {
      _kind = kind;
      _unknownRRule = null;
      for (final f in [
        RoutineFormField.schedule,
        RoutineFormField.days,
        RoutineFormField.interval,
        RoutineFormField.monthday,
      ]) {
        _touched(f);
      }
      // A monthly routine waits, any other lapses, until the owner chooses.
      if (!_missedTouched && kind != null) {
        _missed = kind == RoutineScheduleKind.monthly
            ? RoutineMissed.waits
            : RoutineMissed.lapses;
      }
    });
  }

  (RoutineInput?, String?) _refuse(RoutineFormField field, String message) {
    _invalid = field;
    return (null, message);
  }

  /// The form as a [RoutineInput], or what to fix.
  (RoutineInput?, String?) _input() {
    _invalid = null;
    final name = _name.text.trim();
    if (name.isEmpty) return _refuse(RoutineFormField.name, 'Podaj nazwę.');
    final startTime = _time == null ? null : _hhmm(_time!);
    final stepInputs = [
      for (final s in _steps)
        if (s.text.text.trim().isNotEmpty)
          RoutineStepInput(
            id: s.id,
            text: s.text.text.trim(),
            recipeId: s.recipeId,
          ),
    ];
    final steps = [for (final s in stepInputs) s.text];
    switch (_type) {
      case RoutineKind.oneOff:
        final due = _dueOn;
        if (due == null) {
          return _refuse(RoutineFormField.dueOn, 'Wybierz dzień.');
        }
        return (
          RoutineInput(
            name: name,
            term: OneOffTerm(formatRoutineDay(due), _dueWindow),
            startTime: startTime,
            steps: steps,
            stepInputs: stepInputs,
          ),
          null,
        );
      case RoutineKind.someday:
        return (
          RoutineInput(
            name: name,
            term: const SomedayTerm(),
            startTime: startTime,
            steps: steps,
            stepInputs: stepInputs,
          ),
          null,
        );
      case RoutineKind.recurring:
        break;
    }
    final kind = _kind;
    if (kind == null) {
      return _refuse(RoutineFormField.schedule, 'Wybierz harmonogram.');
    }
    final days = routineWeekdays.where(_days.contains).toList();
    RoutineSchedule schedule;
    switch (kind) {
      case RoutineScheduleKind.daily:
        schedule = const RoutineSchedule.daily();
      case RoutineScheduleKind.weekdays:
        if (days.isEmpty) {
          return _refuse(
            RoutineFormField.days,
            'Wybierz co najmniej jeden dzień tygodnia.',
          );
        }
        schedule = RoutineSchedule.weekdays(days);
      case RoutineScheduleKind.weeks:
        if (days.isEmpty) {
          return _refuse(
            RoutineFormField.days,
            'Wybierz co najmniej jeden dzień tygodnia.',
          );
        }
        final n = int.tryParse(_interval.text.trim());
        if (n == null || n < 2) {
          return _refuse(
            RoutineFormField.interval,
            '„Co N tygodni” potrzebuje N od 2 wzwyż.',
          );
        }
        schedule = RoutineSchedule.weeks(days, n);
      case RoutineScheduleKind.monthly:
        final d = int.tryParse(_monthday.text.trim());
        if (d == null || d < 1 || d > 31) {
          return _refuse(
            RoutineFormField.monthday,
            'Dzień miesiąca od 1 do 31.',
          );
        }
        schedule = RoutineSchedule.monthly(d);
    }
    final from = _today;
    final last = _lastDay;
    if (last != null && last.isBefore(from)) {
      return _refuse(
        RoutineFormField.lastDay,
        'Ostatni dzień nie może być przed dziś.',
      );
    }
    if (last != null && !schedule.occursBetween(from, last)) {
      return _refuse(
        RoutineFormField.lastDay,
        'Między ${formatRoutineDay(from)} a ostatnim dniem nie wypada żaden '
        'dzień tego harmonogramu. Przesuń ostatni dzień albo go usuń.',
      );
    }
    return (
      RoutineInput(
        name: name,
        term: RecurringTerm(schedule.toRRule()),
        startTime: startTime,
        lastDay: last == null ? null : formatRoutineDay(last),
        missed: _missed,
        steps: steps,
        stepInputs: stepInputs,
      ),
      null,
    );
  }

  /// One more step, with the cursor in it.
  void _addStep() {
    final step = _StepField();
    setState(() => _steps.add(step));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _steps.contains(step)) step.focus.requestFocus();
    });
  }

  /// Enter in the step [i] (Z7 D2): on to the next one; in the last one a
  /// new one, unless it is still empty.
  void _nextStep(int i) {
    if (i + 1 < _steps.length) {
      _steps[i + 1].focus.requestFocus();
    } else if (_steps[i].text.text.trim().isNotEmpty) {
      _addStep();
    }
  }

  Future<void> _pickRecipe(_StepField step) async {
    final meal = await pickOwnMeal(context, title: 'Przepis do kroku');
    if (meal == null || !mounted) return;
    setState(() {
      step.recipeId = meal.id;
      step.recipeName = meal.name;
    });
  }

  Future<void> _save() async {
    final (input, problem) = _input();
    setState(() => _validation = problem);
    if (input == null) return;
    await _controller.save(input);
  }

  Future<void> _askOverdue(String day) async {
    final status = await showDialog<OccurrenceStatus>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Zostało otwarte wystąpienie'),
        content: Text(
          'Wystąpienie z $day jest wciąż otwarte. Zmiana '
          'harmonogramu wymaga najpierw odhaczenia go albo pominięcia.',
        ),
        actions: [
          TextButton(
            key: const Key('overdue-cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Anuluj'),
          ),
          TextButton(
            key: const Key('overdue-skip'),
            onPressed: () =>
                Navigator.of(context).pop(OccurrenceStatus.skipped),
            child: const Text('Pomiń'),
          ),
          FilledButton(
            key: const Key('overdue-done'),
            onPressed: () => Navigator.of(context).pop(OccurrenceStatus.done),
            child: const Text('Odhacz'),
          ),
        ],
      ),
    );
    if (status == null) {
      _controller.dismissOverdue();
    } else {
      await _controller.resolveOverdue(status);
    }
  }

  /// Closes the form and keeps what was said of a new one behind it: the
  /// commitment itself is saved by then, so a failure is only told.
  void _leave(Routine saved) {
    final n = _nature;
    final navigator = Navigator.of(context);
    final answers = {
      for (final f in n.fields)
        if (f.value.isNotEmpty) f.key: f.value,
    };
    if (!_isEdit && (n.kind.isNotEmpty || n.importance.isNotEmpty)) {
      unawaited(sayNature(
        ProviderScope.containerOf(context, listen: false),
        ScaffoldMessenger.maybeOf(context),
        NatureSubject.commitment,
        saved.id,
        kind: n.kind.isEmpty ? null : n.kind,
        importance: n.importance.isEmpty ? null : n.importance,
        details: answers.isEmpty ? null : answers,
      ));
    }
    navigator.pop(saved);
  }

  Nature _with({String? kind, String? importance, List<NatureField>? fields}) =>
      Nature(
        kind: kind ?? _nature.kind,
        kindBy: 'owner',
        importance: importance ?? _nature.importance,
        importanceBy: 'owner',
        fields: fields ?? _nature.fields,
      );

  Widget _natureOfNew(NatureWords words) => NatureEditor(
    inForm: true,
    words: words,
    nature: _nature,
    onKind: (v) => setState(
      () => _nature = _with(
        kind: v,
        fields: [
          for (final f in words.kind(v)?.fields ?? const <NatureField>[])
            NatureField(key: f.key, label: f.label, value: _answers[f.key] ?? ''),
        ],
      ),
    ),
    onImportance: (v) => setState(() => _nature = _with(importance: v)),
    onAnswer: (key, text) async {
      _answers[key] = text;
      setState(
        () => _nature = _with(
          fields: [
            for (final f in _nature.fields)
              f.key == key
                  ? NatureField(key: key, label: f.label, value: text)
                  : f,
          ],
        ),
      );
      return true;
    },
  );

  Future<DateTime?> _pickDay(DateTime? initial, DateTime first) =>
      showDatePicker(
        context: context,
        initialDate: initial ?? first,
        firstDate: first,
        lastDate: DateTime(first.year + 5),
      );

  // ⌘↩ saves, as "Zapisz" does, when it is enabled (A29).
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(routineFormControllerProvider(widget.editId));
    return SubmitScope(
      onSubmit: state.saving || state.loading || state.saved != null
          ? null : _save,
      child: _page(context, state),
    );
  }

  Widget _page(BuildContext context, RoutineFormState state) {
    ref.listen<RoutineFormState>(routineFormControllerProvider(widget.editId), (
      prev,
      next,
    ) {
      if (next.saved != null && prev?.saved == null) {
        _leave(next.saved!);
      }
      if (next.overdueDay != null && prev?.overdueDay != next.overdueDay) {
        _askOverdue(next.overdueDay!);
      }
    });
    if (!_filled && state.routine != null) _fill(state.routine!);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edycja' : 'Nowa rutyna lub zadanie'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              key: const Key('routine-save'),
              onPressed:
                  state.saving || state.loading || state.saved != null
                  ? null : _save,
              child: state.saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Zapisz'),
            ),
          ),
        ],
      ),
      body: state.loading
          ? const Center(child: CircularProgressIndicator())
          : (_isEdit && state.routine == null)
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(state.error ?? 'Nie wczytano rutyny'),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: _controller.load,
                    child: const Text('Spróbuj ponownie'),
                  ),
                ],
              ),
            )
          : _form(context, state),
    );
  }

  Widget _form(BuildContext context, RoutineFormState state) {
    final theme = Theme.of(context);
    final marked = _invalid ?? state.errorField;
    final problem = _validation ?? state.error;
    InputDecoration deco(
      String label,
      RoutineFormField field, {
      String? hint,
    }) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
      errorText: marked == field ? '' : null,
      errorStyle: const TextStyle(height: 0, fontSize: 0),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  problem,
                  key: const Key('routine-problem'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            TextField(
              key: const Key('routine-name'),
              controller: _name,
              maxLength: PaLimits.commitmentName,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: [RuneLimit(PaLimits.commitmentName)],
              buildCounter: nearLimitCounter,
              autofocus: !_isEdit,
              decoration: deco('Nazwa', RoutineFormField.name),
              onChanged: (_) => setState(() => _touched(RoutineFormField.name)),
            ),
            const SizedBox(height: 16),
            SegmentedButton<RoutineKind>(
              key: const Key('routine-kind'),
              segments: [
                for (final k in RoutineKind.values)
                  ButtonSegment(value: k, label: Text(kindLabel(k))),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 16),
            ...switch (_type) {
              RoutineKind.recurring => _recurring(theme, deco),
              RoutineKind.oneOff => _oneOff(marked),
              RoutineKind.someday => [
                Text(
                  'Bez dnia: czeka, aż je zrobisz.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            },
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Godzina'),
                const SizedBox(width: 12),
                OutlinedButton(
                  key: const Key('routine-time'),
                  onPressed: () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: _time ?? const TimeOfDay(hour: 9, minute: 0),
                    );
                    if (t != null) setState(() => _time = t);
                  },
                  child: Text(_time == null ? 'bez godziny' : _hhmm(_time!)),
                ),
                if (_time != null)
                  IconButton(
                    tooltip: 'Usuń godzinę',
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() => _time = null),
                  ),
              ],
            ),
            if (!_isEdit)
              if (ref.watch(natureWordsProvider).valueOrNull
                  case final words?) ...[
                const SizedBox(height: 24),
                Text(
                  'Rodzaj i ważność (gdy pominiesz, PA zgadnie)',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                _natureOfNew(words),
              ],
            const SizedBox(height: 24),
            Text('Kroki', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            for (var i = 0; i < _steps.length; i++)
              Padding(
                // The field stays with its step when one above it goes.
                key: ObjectKey(_steps[i]),
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: Key('routine-step-$i'),
                        controller: _steps[i].text,
                        focusNode: _steps[i].focus,
                        // Enter keeps the cursor for [_nextStep].
                        onEditingComplete: () {},
                        onSubmitted: (_) => _nextStep(i),
                        decoration: InputDecoration(
                          isDense: true,
                          border: const OutlineInputBorder(),
                          hintText: 'Krok ${i + 1}',
                          helperText: _steps[i].recipeLine,
                        ),
                        // The recipe a text names goes when the text does.
                        onChanged: _steps[i].named == null
                            ? null
                            : (_) => setState(() {}),
                      ),
                    ),
                    if (_steps[i].recipeId == null)
                      IconButton(
                        key: Key('routine-step-recipe-$i'),
                        tooltip: 'Połącz z przepisem',
                        icon: const Icon(Icons.menu_book_outlined),
                        onPressed: () => _pickRecipe(_steps[i]),
                      )
                    else
                      IconButton(
                        key: Key('routine-step-unlink-$i'),
                        tooltip: 'Odłącz przepis',
                        icon: const Icon(Icons.link_off),
                        onPressed: () => setState(_steps[i].unlink),
                      ),
                    IconButton(
                      tooltip: 'Usuń krok',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => setState(() {
                        _steps.removeAt(i).dispose();
                        if (_steps.isEmpty) _steps.add(_StepField());
                      }),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('routine-add-step'),
                onPressed: _addStep,
                icon: const Icon(Icons.add),
                label: const Text('Dodaj krok'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _recurring(
    ThemeData theme,
    InputDecoration Function(String, RoutineFormField, {String? hint}) deco,
  ) {
    final kind = _kind;
    return [
      if (_unknownRRule != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Harmonogram „$_unknownRRule” nie mieści się w formularzu: '
            'wybierz nowy.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      DropdownButtonFormField<RoutineScheduleKind>(
        key: const Key('routine-schedule'),
        initialValue: kind,
        decoration: deco('Harmonogram', RoutineFormField.schedule),
        items: const [
          DropdownMenuItem(
            value: RoutineScheduleKind.daily,
            child: Text('Codziennie'),
          ),
          DropdownMenuItem(
            value: RoutineScheduleKind.weekdays,
            child: Text('Wybrane dni tygodnia'),
          ),
          DropdownMenuItem(
            value: RoutineScheduleKind.weeks,
            child: Text('Co N tygodni'),
          ),
          DropdownMenuItem(
            value: RoutineScheduleKind.monthly,
            child: Text('Dzień miesiąca'),
          ),
        ],
        onChanged: _setKind,
      ),
      if (kind == RoutineScheduleKind.weekdays ||
          kind == RoutineScheduleKind.weeks) ...[
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          children: [
            for (final d in routineWeekdays)
              FilterChip(
                key: Key('routine-day-$d'),
                label: Text(weekdayShort[d]!),
                selected: _days.contains(d),
                onSelected: (on) => setState(() {
                  on ? _days.add(d) : _days.remove(d);
                  _touched(RoutineFormField.days);
                }),
              ),
          ],
        ),
      ],
      if (kind == RoutineScheduleKind.weeks) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: SizedBox(
            width: 160,
            child: TextField(
              key: const Key('routine-interval'),
              controller: _interval,
              keyboardType: TextInputType.number,
              decoration: deco('Co ile tygodni', RoutineFormField.interval),
              onChanged: (_) =>
                  setState(() => _touched(RoutineFormField.interval)),
            ),
          ),
        ),
      ],
      if (kind == RoutineScheduleKind.monthly) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: SizedBox(
            width: 160,
            child: TextField(
              key: const Key('routine-monthday'),
              controller: _monthday,
              keyboardType: TextInputType.number,
              decoration: deco('Dzień miesiąca', RoutineFormField.monthday),
              onChanged: (_) =>
                  setState(() => _touched(RoutineFormField.monthday)),
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      Row(
        children: [
          const Text('Ostatni dzień'),
          const SizedBox(width: 12),
          OutlinedButton(
            key: const Key('routine-last-day'),
            onPressed: () async {
              final d = await _pickDay(_lastDay, _today);
              if (d != null) {
                setState(() {
                  _lastDay = d;
                  _touched(RoutineFormField.lastDay);
                });
              }
            },
            child: Text(
              _lastDay == null ? 'bez końca' : formatRoutineDay(_lastDay!),
            ),
          ),
          if (_lastDay != null)
            IconButton(
              tooltip: 'Bez końca',
              icon: const Icon(Icons.clear),
              onPressed: () => setState(() {
                _lastDay = null;
                _touched(RoutineFormField.lastDay);
              }),
            ),
        ],
      ),
      const SizedBox(height: 16),
      Text(
        'Gdy nikt nie odhaczy jej w jej dniu',
        style: theme.textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      SegmentedButton<RoutineMissed>(
        key: const Key('routine-missed'),
        segments: const [
          ButtonSegment(value: RoutineMissed.lapses, label: Text('Przepada')),
          ButtonSegment(value: RoutineMissed.waits, label: Text('Czeka')),
        ],
        selected: {_missed},
        onSelectionChanged: (s) => setState(() {
          _missed = s.first;
          _missedTouched = true;
        }),
      ),
    ];
  }

  List<Widget> _oneOff(RoutineFormField? marked) => [
    Row(
      children: [
        const Text('Dzień'),
        const SizedBox(width: 12),
        OutlinedButton(
          key: const Key('routine-due-on'),
          style: marked == RoutineFormField.dueOn
              ? OutlinedButton.styleFrom(
                  side: BorderSide(color: Theme.of(context).colorScheme.error),
                )
              : null,
          onPressed: () async {
            final d = await _pickDay(_dueOn, _today);
            if (d != null) {
              setState(() {
                _dueOn = d;
                _touched(RoutineFormField.dueOn);
              });
            }
          },
          child: Text(_dueOn == null ? 'wybierz' : formatRoutineDay(_dueOn!)),
        ),
        const SizedBox(width: 16),
        DropdownButton<TimeWindow>(
          key: const Key('routine-window'),
          value: _dueWindow,
          items: const [
            DropdownMenuItem(value: TimeWindow.day, child: Text('tego dnia')),
            DropdownMenuItem(
              value: TimeWindow.week,
              child: Text('w ciągu tygodnia od niego'),
            ),
            DropdownMenuItem(
              value: TimeWindow.month,
              child: Text('w ciągu miesiąca od niego'),
            ),
          ],
          onChanged: (w) => setState(() => _dueWindow = w ?? TimeWindow.day),
        ),
      ],
    ),
  ];
}
