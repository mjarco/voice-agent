import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:pa_core/core/models/field_limits.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/core/text_limit.dart';
import 'package:desk_agent/features/common/routines/routine_draft.dart';
import 'package:desk_agent/features/common/routines/routine_form_controller.dart';
import 'package:desk_agent/features/common/routines/routine_words.dart';
import 'package:desk_agent/features/common/mentionable.dart';

/// The name of a routine or a task, up to personal-agent's limit.
class RoutineNameField extends StatelessWidget {
  const RoutineNameField({
    super.key,
    required this.draft,
    required this.onChanged,
    this.focusNode,
    this.autofocus = false,
    this.marked = false,
    this.style,
  });

  final RoutineDraft draft;
  final VoidCallback onChanged;
  final FocusNode? focusNode;
  final bool autofocus;

  /// The save refused it.
  final bool marked;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Mentionable(
    controller: draft.name,
    child: TextField(
      key: const Key('routine-name'),
      controller: draft.name,
      focusNode: focusNode,
      style: style,
      // By E or ⌘L the cursor comes to add, not to write it over.
      selectAllOnFocus: false,
      maxLength: PaLimits.commitmentName,
      maxLengthEnforcement: MaxLengthEnforcement.none,
      inputFormatters: [RuneLimit(PaLimits.commitmentName)],
      buildCounter: nearLimitCounter,
      autofocus: autofocus,
      decoration: routineFieldDecoration('Nazwa', marked: marked),
      onChanged: (_) => onChanged(),
    ),
  );
}

/// What the owner wants to remember of it (Z8 D1): text of several lines.
class RoutineDescriptionField extends StatelessWidget {
  const RoutineDescriptionField({
    super.key,
    required this.draft,
    required this.onChanged,
  });

  final RoutineDraft draft;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Mentionable(
    controller: draft.description,
    child: TextField(
      key: const Key('routine-description'),
      controller: draft.description,
      selectAllOnFocus: false,
      minLines: 2,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      maxLength: PaLimits.commitmentDescription,
      maxLengthEnforcement: MaxLengthEnforcement.none,
      inputFormatters: [RuneLimit(PaLimits.commitmentDescription)],
      buildCounter: nearLimitCounter,
      decoration: routineFieldDecoration(
        'Opis',
        hint: 'Co warto pamiętać: adres, ustalenia, o co zapytać',
      ).copyWith(alignLabelWithHint: true),
      onChanged: (_) => onChanged(),
    ),
  );
}

InputDecoration routineFieldDecoration(
  String label, {
  String? hint,
  bool marked = false,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  border: const OutlineInputBorder(),
  errorText: marked ? '' : null,
  errorStyle: const TextStyle(height: 0, fontSize: 0),
);

/// When a routine or a task is due: recurring, once or some day, with the
/// schedule or the day, and the hour.
class RoutineTermFields extends StatefulWidget {
  const RoutineTermFields({
    super.key,
    required this.draft,
    required this.today,
    required this.marked,
    required this.onChanged,
    this.days = false,
  });

  final RoutineDraft draft;
  final DateTime today;

  /// For a new one (Z13): the nearest days to pick in one move, in place of
  /// the bare choice of its type.
  final bool days;

  /// The field the save refused.
  final RoutineFormField? marked;

  final VoidCallback onChanged;

  @override
  State<RoutineTermFields> createState() => _RoutineTermFieldsState();
}

class _RoutineTermFieldsState extends State<RoutineTermFields> {
  RoutineDraft get _draft => widget.draft;

  void _change(VoidCallback change) {
    // A picker may close after the fields were folded or the page left.
    if (!mounted) return;
    setState(change);
    widget.onChanged();
  }

  /// A day from today on; a picked one already past opens on today.
  Future<DateTime?> _pickDay(DateTime? initial) => showDatePicker(
    context: context,
    initialDate: initial == null || initial.isBefore(widget.today)
        ? widget.today
        : initial,
    firstDate: widget.today,
    lastDate: DateTime(widget.today.year + 5),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final marked = widget.marked;
    InputDecoration deco(String label, RoutineFormField field) =>
        routineFieldDecoration(label, marked: marked == field);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.days)
          _nearDays()
        else
          SegmentedButton<RoutineKind>(
            key: const Key('routine-kind'),
            segments: [
              for (final k in RoutineKind.values)
                ButtonSegment(value: k, label: Text(kindLabel(k))),
            ],
            selected: {_draft.type},
            onSelectionChanged: (s) => _change(() => _draft.type = s.first),
          ),
        const SizedBox(height: 16),
        ...switch (_draft.type) {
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
                  initialTime:
                      _draft.time ?? const TimeOfDay(hour: 9, minute: 0),
                );
                if (t != null) _change(() => _draft.time = t);
              },
              child: Text(
                _draft.time == null ? 'bez godziny' : hhmm(_draft.time!),
              ),
            ),
            if (_draft.time != null)
              IconButton(
                tooltip: 'Usuń godzinę',
                icon: const Icon(Icons.clear),
                onPressed: () => _change(() => _draft.time = null),
              ),
          ],
        ),
      ],
    );
  }

  Widget _nearDays() {
    final today = widget.today;
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final due = _draft.type == RoutineKind.oneOff ? _draft.dueOn : null;
    void on(DateTime day) => _change(() {
      _draft
        ..type = RoutineKind.oneOff
        ..dueOn = day;
    });
    Widget chip(String key, String label, bool chosen, VoidCallback pick) =>
        ChoiceChip(
          key: Key('routine-when-$key'),
          label: Text(label),
          selected: chosen,
          onSelected: (_) => pick(),
        );
    return Wrap(
      key: const Key('routine-kind'),
      spacing: 8,
      runSpacing: 8,
      children: [
        chip(
          'someday',
          'Kiedyś',
          _draft.type == RoutineKind.someday,
          () => _change(() => _draft.type = RoutineKind.someday),
        ),
        chip('today', 'Dziś', due == today, () => on(today)),
        chip('tomorrow', 'Jutro', due == tomorrow, () => on(tomorrow)),
        chip(
          'day',
          'Dzień…',
          _draft.type == RoutineKind.oneOff && due != today && due != tomorrow,
          () async {
            final day = await _pickDay(_draft.dueOn);
            if (day != null) on(day);
          },
        ),
        chip(
          'recurring',
          'Powtarzaj',
          _draft.type == RoutineKind.recurring,
          () => _change(() => _draft.type = RoutineKind.recurring),
        ),
      ],
    );
  }

  List<Widget> _recurring(
    ThemeData theme,
    InputDecoration Function(String, RoutineFormField) deco,
  ) {
    final kind = _draft.schedule;
    return [
      if (_draft.unknownRRule != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'Harmonogram „${_draft.unknownRRule}” nie mieści się w formularzu: '
            'wybierz nowy.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      // It keeps its own choice, so another schedule builds it anew.
      KeyedSubtree(
        key: ValueKey(_draft.schedule),
        child: DropdownButtonFormField<RoutineScheduleKind>(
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
          onChanged: (k) => _change(() => _draft.setSchedule(k)),
        ),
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
                selected: _draft.days.contains(d),
                onSelected: (on) => _change(() {
                  on ? _draft.days.add(d) : _draft.days.remove(d);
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
              controller: _draft.interval,
              keyboardType: TextInputType.number,
              decoration: deco('Co ile tygodni', RoutineFormField.interval),
              onChanged: (_) => _change(() {}),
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
              controller: _draft.monthday,
              keyboardType: TextInputType.number,
              decoration: deco('Dzień miesiąca', RoutineFormField.monthday),
              onChanged: (_) => _change(() {}),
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
              final d = await _pickDay(_draft.lastDay);
              if (d != null) {
                _change(() {
                  _draft.lastDay = d;
                });
              }
            },
            child: Text(
              _draft.lastDay == null
                  ? 'bez końca'
                  : formatRoutineDay(_draft.lastDay!),
            ),
          ),
          if (_draft.lastDay != null)
            IconButton(
              tooltip: 'Bez końca',
              icon: const Icon(Icons.clear),
              onPressed: () => _change(() {
                _draft.lastDay = null;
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
        selected: {_draft.missed},
        onSelectionChanged: (s) => _change(() {
          _draft.missed = s.first;
          _draft.missedTouched = true;
        }),
      ),
    ];
  }

  List<Widget> _oneOff(RoutineFormField? marked) => [
    // The window goes under the day where there is little room.
    Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        const Text('Dzień'),
        OutlinedButton(
          key: const Key('routine-due-on'),
          style: marked == RoutineFormField.dueOn
              ? OutlinedButton.styleFrom(
                  side: BorderSide(color: Theme.of(context).colorScheme.error),
                )
              : null,
          onPressed: () async {
            final d = await _pickDay(_draft.dueOn);
            if (d != null) {
              _change(() {
                _draft.dueOn = d;
              });
            }
          },
          child: Text(
            _draft.dueOn == null ? 'wybierz' : formatRoutineDay(_draft.dueOn!),
          ),
        ),
        DropdownButton<TimeWindow>(
          key: const Key('routine-window'),
          value: _draft.dueWindow,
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
          onChanged: (w) =>
              _change(() => _draft.dueWindow = w ?? TimeWindow.day),
        ),
      ],
    ),
  ];
}

/// Runs [save] and, while the routine owes a day, asks to tick it off or skip
/// it and saves the same edit again. The saved routine, or null when it was
/// refused or called off ([RoutineFormController.current] says why).
Future<Routine?> saveAskingForOwedDay(
  BuildContext context,
  RoutineFormController controller,
  Future<void> Function() save,
) async {
  await save();
  while (controller.mounted) {
    final state = controller.current;
    if (state.saved != null) return state.saved;
    final day = state.overdueDay;
    if (day == null || !context.mounted) return null;
    final status = await _askOwedDay(context, day);
    if (!controller.mounted) return null;
    if (status == null) {
      controller.dismissOverdue();
      return null;
    }
    await controller.resolveOverdue(status);
  }
  return null;
}

Future<OccurrenceStatus?> _askOwedDay(BuildContext context, String day) =>
    showDialog<OccurrenceStatus>(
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
