import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';

import 'package:desk_agent/features/matters/matter_order.dart';
import 'package:desk_agent/features/matters/matter_tree.dart';

MatterSummary _m(String id, {String? due, int overdue = 0}) =>
    MatterSummary.fromMap({
      'id': id,
      'title': id,
      'progress': {
        'done': 0,
        'open': 1,
        'overdue': overdue,
        if (overdue > 0) 'tone': 'red',
        if (due != null)
          'next': {
            'routine_id': 'r',
            'name': 'x',
            'matter_id': id,
            'due_on': due,
          },
      },
    });

void main() {
  test('by the last move as sent, by urgency, by name', () {
    final nodes = buildMatterTree([
      _m('Żagle'),
      _m('Auto', due: '2027-02-01'),
      _m('łazienka', due: '2027-01-05'),
      _m('Meble', due: '2027-01-02', overdue: 1),
      _m('Balkon'),
    ]);
    List<String> ids(MatterOrder o) => [
      for (final n in inOrder(nodes, o)) n.id,
    ];
    expect(ids(MatterOrder.activity), [
      'Żagle', 'Auto', 'łazienka', 'Meble', 'Balkon', //
    ]);
    expect(ids(MatterOrder.urgency), [
      'Meble', 'łazienka', 'Auto', 'Żagle', 'Balkon', //
    ]);
    expect(ids(MatterOrder.name), [
      'Auto', 'Balkon', 'łazienka', 'Meble', 'Żagle', //
    ]);
  });
}
