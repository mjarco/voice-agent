import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/agenda.dart';

void main() {
  test('days are read one by one, every_day kept and written', () {
    final days = AgendaDays.fromMap({
      'from': '2026-12-28',
      'to': '2026-12-28',
      'today': '2026-12-28',
      'days': [
        {
          'date': '2026-12-28',
          'granularity': 'day',
          'from': '2026-12-28',
          'to': '2026-12-28',
          'routine_items': [
            {
              'routine_id': 'r',
              'routine_name': 'Leki',
              'kind': 'recurring',
              'scheduled_for': '2026-12-28',
              'overdue': false,
              'every_day': true,
            },
            {
              'routine_id': 's',
              'routine_name': 'Terapia',
              'kind': 'recurring',
              'scheduled_for': '2026-12-28',
              'overdue': false,
            },
          ],
        },
      ],
    });
    expect(days.today, '2026-12-28');
    final items = days.days.single.routineItems;
    expect([for (final i in items) i.everyDay], [true, false]);
    expect(items.first.toMap()['every_day'], true);
    expect(items.last.toMap().containsKey('every_day'), false);
  });
}
