import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/features/agenda/routines/routine_draft.dart';

final _today = DateTime(2026, 12, 29); // a Tuesday

const _a = RoutineStep(id: 'a', text: 'jeden', sortOrder: 0);
const _b = RoutineStep(id: 'b', text: 'dwa', sortOrder: 1);

Routine _task({
  String name = 'Hydraulik',
  String description = '',
  String? startTime = '09:00',
  List<RoutineStep> steps = const [_a],
}) => sampleRoutine(
  id: 'r1',
  name: name,
  dueOn: '2026-12-30',
  startTime: startTime,
  description: description,
  steps: steps,
);

/// What a save would send now.
Map<String, dynamic> _patch(RoutineDraft d) {
  final (input, problem) = d.input(_today);
  expect(problem, isNull);
  return RoutinePatch.between(
    d.base!,
    input!,
    today: '2026-12-29',
  ).toMap();
}

void main() {
  RoutineDraft open(Routine r) {
    final d = RoutineDraft()..take(r, _today);
    addTearDown(d.dispose);
    return d;
  }

  List<String> texts(RoutineDraft d) => [for (final s in d.steps) s.text.text];

  test('typed while a save is on its way: the next save sends that alone, '
      'not what someone else changed', () {
    final d = open(_task());
    d.description.text = 'a';
    final sent = d.sending;
    d.description.text = 'ab';
    d.saved(_task(description: 'a', startTime: '10:00'), _today, sent: sent);
    expect(d.time, const TimeOfDay(hour: 10, minute: 0));
    expect(_patch(d), {'description': 'ab'});
  });

  test('a new step gets its id from the save, also changed or removed '
      'meanwhile', () {
    for (final removed in [false, true]) {
      final d = open(_task());
      final added = StepField(text: 'dwa');
      d.steps.add(added);
      final sent = d.sending;
      if (removed) {
        d.steps.remove(added);
      } else {
        added.text.text = 'dwa i pół';
      }
      d.saved(_task(steps: const [_a, _b]), _today, sent: sent);
      expect(texts(d), removed ? ['jeden'] : ['jeden', 'dwa i pół']);
      expect(d.dirty, isTrue);
      expect(d.steps.last.id, removed ? 'a' : 'b');
    }
  });

  test('steps changed elsewhere while one is reworded: added and removed '
      'ones follow, the reworded one stays', () {
    final d = open(_task(steps: const [_a, _b]));
    d.steps.first.text.text = 'jeden, pilnie';
    const c = RoutineStep(id: 'c', text: 'trzy', sortOrder: 2);
    d.take(_task(steps: const [_a, _b, c]), _today);
    expect(texts(d), ['jeden, pilnie', 'dwa', 'trzy']);
    d.take(_task(steps: const [_a, c]), _today);
    expect(texts(d), ['jeden, pilnie', 'trzy']);
    // Removed elsewhere, the one being written stays, as a new one.
    d.take(_task(steps: const [c]), _today);
    expect(texts(d), ['jeden, pilnie', 'trzy']);
    expect(d.steps.first.id, isNull);
    // One the owner removed does not come back.
    d.steps.removeLast().dispose();
    d.take(_task(name: 'Inny', steps: const [c]), _today);
    expect(texts(d), ['jeden, pilnie']);
    expect(d.name.text, 'Inny');
  });

  test('a routine whose rule the form does not know, or with no day left, '
      'saves a description and leaves its term', () {
    for (final r in [
      sampleRoutine(rrule: 'FREQ=MONTHLY;BYDAY=1MO'),
      sampleRoutine(
        rrule: 'FREQ=WEEKLY;BYDAY=MO;UNTIL=20261231T235959Z',
        lastDay: '2026-12-31',
      ),
    ]) {
      final d = open(r);
      d.description.text = 'notatka';
      expect(_patch(d), {'description': 'notatka'});
      // A term the owner does change is judged.
      d.lastDay = DateTime(2026, 12, 30);
      expect(d.input(_today).$2, isNotNull);
    }
  });

  test('a space at the end is no change, and the cursor stays after a '
      'save', () {
    final d = open(_task());
    final step = d.steps.first;
    step.text.value = const TextEditingValue(
      text: 'jeden, pilnie ',
      selection: TextSelection.collapsed(offset: 5),
    );
    d.saved(
      _task(
        steps: const [RoutineStep(id: 'a', text: 'jeden, pilnie', sortOrder: 0)],
      ),
      _today,
      sent: d.sending,
    );
    expect(d.dirty, isFalse);
    expect(d.steps.single, same(step));
    expect(step.text.selection.baseOffset, 5);
  });

  test('a rule the form shows takes the old hint away', () {
    final d = open(sampleRoutine(rrule: 'FREQ=MONTHLY;BYDAY=1MO'));
    expect(d.unknownRRule, isNotNull);
    d.take(sampleRoutine(), _today);
    expect(d.unknownRRule, isNull);
  });
}
