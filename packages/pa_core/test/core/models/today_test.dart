import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/today.dart';

void main() {
  test('reads the view of ADR-API-124 with its calls', () {
    final v = TodayView.fromMap({
      'day': '2026-11-15',
      'title': 'Niedziela, 15 listopada',
      'food': {
        'has_target': true,
        'left_kcal': 540,
        'reserve_kcal': 600,
        'warning': 'low',
        'line': 'Zostało 540 kcal — mniej niż zapas',
        'next_meal': {'menu_entry_id': 'm1', 'slot_label': 'Kolacja', 'name': 'Sałatka', 'kcal': 450},
        'nudge': null,
      },
      'agenda': {
        'items': [
          {'kind': 'meeting', 'time': '16:00', 'title': 'Dentysta'},
          {
            'kind': 'task',
            'key': 'r:a:2026-11-12',
            'routine_id': 'a',
            'title': 'Czynsz',
            'overdue': true,
            'note': 'od 12.11',
            'done': {'method': 'POST', 'path': '/api/v1/routines/a/resolve', 'body': {'status': 'done'}},
            'undo': {'method': 'DELETE', 'path': '/api/v1/routines/a/resolve?scheduled_for=2026-11-12'},
          },
        ],
        'tasks_open': 1,
        'tasks_overdue': 1,
      },
      'matters': {'in_progress': 0, 'items': []},
      'shopping': {'to_buy': 2, 'line': 'Spożywczy 2', 'stores': [{'id': 'grocery', 'label': 'Spożywczy', 'count': 2}]},
    });
    expect(v.food.warning, FoodWarning.low);
    expect(v.food.nextMeal!.slotLabel, 'Kolacja');
    expect(v.agenda.items.first.isTask, isFalse);
    final task = v.agenda.items[1];
    expect(task.isTask, isTrue);
    expect(task.done!.apiPath, '/routines/a/resolve');
    expect(task.undo!.apiPath, '/routines/a/resolve?scheduled_for=2026-11-12');
    expect(task.skip, isNull);
    expect(v.shopping.storeIds, ['grocery']);
  });

  test('a missing block reads as empty, not as a crash', () {
    final v = TodayView.fromMap({'day': '2026-11-15'});
    expect(v.food.hasTarget, isFalse);
    expect(v.agenda.items, isEmpty);
    expect(v.food.warning, FoodWarning.none);
  });

  test('reads the attention state (ADR-API-139)', () {
    final v = TodayView.fromMap({
      'day': '2026-11-15',
      'attention': {
        'level': 'orange',
        'reasons': ['task_overdue', 'diet_unfilled'],
        'line': '2 zadania po terminie, brak posiłku.',
      },
    });
    expect(v.attention.isOrange, isTrue);
    expect(v.attention.reasons, ['task_overdue', 'diet_unfilled']);
    expect(v.attention.line, '2 zadania po terminie, brak posiłku.');
  });

  test('a missing attention block is quiet (grey), not a crash', () {
    final v = TodayView.fromMap({'day': '2026-11-15'});
    expect(v.attention.isOrange, isFalse);
    expect(v.attention.level, 'none');
    expect(v.attention.reasons, isEmpty);
    expect(v.attention.line, '');
  });

  test('reads the next step of a matter (ADR-CORE-141), kept without a row', () {
    final v = TodayView.fromMap({
      'day': '2026-12-23',
      'agenda': {
        'items': [
          {'kind': 'task', 'key': 'r:a:2026-12-23', 'routine_id': 'a', 'title': 'Czynsz'},
        ],
      },
      'next_step': {
        'routine_id': 'r1',
        'title': 'Wybrać prezent',
        'matter_id': 'c1',
        'matter_title': 'Prezent dla mamy',
        'path': ['Prezenty', 'Prezent dla mamy', 7],
        'due_on': '2026-12-24',
        'line': 'Następny krok w sprawie Prezenty › Prezent dla mamy: Wybrać prezent',
      },
    });
    final n = v.nextStep!;
    expect(n.routineId, 'r1');
    expect(n.title, 'Wybrać prezent');
    expect(n.matterId, 'c1');
    expect(n.path, ['Prezenty', 'Prezent dla mamy']);
    expect(n.dueOn, '2026-12-24');
    expect(n.line, startsWith('Następny krok'));
    expect(v.withoutItem('r:a:2026-12-23').nextStep, same(n));
  });

  test('no next step, a null one or a malformed one reads as none', () {
    expect(TodayView.fromMap({'day': '2026-12-23'}).nextStep, isNull);
    expect(TodayView.fromMap({'day': '2026-12-23', 'next_step': null}).nextStep, isNull);
    expect(
      TodayView.fromMap({
        'day': '2026-12-23',
        'next_step': {'title': 'bez id', 'matter_id': 'c1'},
      }).nextStep,
      isNull,
    );
  });
}
