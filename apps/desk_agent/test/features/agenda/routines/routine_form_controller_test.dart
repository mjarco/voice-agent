import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/features/agenda/routines/routine_form_controller.dart';

DateTime _clock() => DateTime(2026, 12, 22, 10);

const _input = RoutineInput(
  name: 'Podlać kwiaty',
  term: RecurringTerm('FREQ=WEEKLY;BYDAY=MO'),
);

void main() {
  group('RoutineFormController', () {
    test('a new routine is created with the input', () async {
      final repo = FakeRoutinesRepository();
      final c = RoutineFormController(repo, null, clock: _clock);
      await c.save(_input);
      expect(repo.calls, ['create']);
      expect(repo.lastInput!.name, 'Podlać kwiaty');
      expect(c.current.saved, isNotNull);
    });

    test(
      'a name already on the list saves nothing and marks the name',
      () async {
        final repo = FakeRoutinesRepository()
          ..saveAnswers.add(
            sampleRoutine(name: 'Podlać kwiaty', existing: true),
          );
        final c = RoutineFormController(repo, null, clock: _clock);
        await c.save(_input);
        expect(c.current.saved, isNull);
        expect(c.current.errorField, RoutineFormField.name);
        expect(c.current.error, contains('już jest na liście'));
      },
    );

    test('a create is sent with a source personal-agent accepts', () {
      // PA validates source as web / phone / chat / migration (A10 D2).
      expect(_input.toCreateMap()['source'], 'phone');
    });

    test('an edit with nothing changed sends nothing', () async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(
          id: 'r1',
          name: 'Podlać kwiaty',
          rrule: 'FREQ=WEEKLY;BYDAY=MO',
        );
      final c = RoutineFormController(repo, 'r1', clock: _clock);
      await Future<void>.delayed(Duration.zero);
      await c.save(_input);
      expect(repo.calls, ['detail r1']);
      expect(c.current.error, 'Nic się nie zmieniło.');
    });

    test(
      'an owed day asks, is resolved, and the same edit is sent again',
      () async {
        final repo = FakeRoutinesRepository()
          ..detail = sampleRoutine(id: 'r1', name: 'Podlać kwiaty')
          ..saveAnswers.addAll([
            RoutineOverdueException(
              'open',
              routineId: 'r1',
              scheduledFor: '2026-12-21',
            ),
            sampleRoutine(id: 'r1', name: 'Podlać kwiaty'),
          ]);
        final c = RoutineFormController(repo, 'r1', clock: _clock);
        await Future<void>.delayed(Duration.zero);
        await c.save(_input);
        expect(c.current.overdueDay, '2026-12-21');
        expect(c.current.saved, isNull);

        await c.resolveOverdue(OccurrenceStatus.skipped);
        expect(repo.calls, [
          'detail r1',
          'edit r1',
          'resolve r1 2026-12-21 skipped',
          'edit r1',
        ]);
        expect(repo.lastPatch!.term, isA<RecurringTerm>());
        expect(c.current.saved, isNotNull);
      },
    );

    test('cancelling the owed-day question leaves the form unsaved', () async {
      final repo = FakeRoutinesRepository()
        ..detail = sampleRoutine(id: 'r1', name: 'Podlać kwiaty')
        ..saveAnswers.add(
          RoutineOverdueException(
            'open',
            routineId: 'r1',
            scheduledFor: '2026-12-21',
          ),
        );
      final c = RoutineFormController(repo, 'r1', clock: _clock);
      await Future<void>.delayed(Duration.zero);
      await c.save(_input);
      c.dismissOverdue();
      expect(c.current.overdueDay, isNull);
      await c.resolveOverdue(OccurrenceStatus.done);
      expect(repo.calls.where((x) => x.startsWith('resolve')), isEmpty);
    });

    test('an invalid rule with a last day marks the last day', () async {
      final repo = FakeRoutinesRepository()
        ..saveAnswers.add(RoutineInvalidRRuleException('no day left'));
      final c = RoutineFormController(repo, null, clock: _clock);
      await c.save(
        const RoutineInput(
          name: 'x',
          term: RecurringTerm('FREQ=DAILY'),
          lastDay: '2026-12-23',
        ),
      );
      expect(c.current.errorField, RoutineFormField.lastDay);
    });
  });
}
