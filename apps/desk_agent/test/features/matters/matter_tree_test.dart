import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';

import 'package:desk_agent/features/matters/matter_tree.dart';

MatterSummary _m(String id, {String? parent}) =>
    MatterSummary.fromMap({'id': id, 'title': id, 'parent_id': ?parent});

void main() {
  test('builds the tree in the server order', () {
    final roots = buildMatterTree([
      _m('a'),
      _m('a1', parent: 'a'),
      _m('b'),
      _m('a2', parent: 'a'),
      _m('a1x', parent: 'a1'),
    ]);
    expect(roots.map((n) => n.id), ['a', 'b']);
    expect(roots[0].children.map((n) => n.id), ['a1', 'a2']);
    expect(roots[0].children[0].children.single.id, 'a1x');
  });

  test('a mini matter whose parent is not listed stands at the top', () {
    final roots = buildMatterTree([_m('x', parent: 'gone'), _m('b')]);
    expect(roots.map((n) => n.id), ['x', 'b']);
  });

  test('a cycle in what was sent does not loop or lose a matter', () {
    final roots = buildMatterTree([
      _m('a', parent: 'b'),
      _m('b', parent: 'a'),
      _m('c', parent: 'c'),
    ]);
    final all = <String>[];
    void walk(MatterTreeNode n) {
      all.add(n.id);
      n.children.forEach(walk);
    }

    roots.forEach(walk);
    expect(all.toSet(), {'a', 'b', 'c'});
    expect(all.length, 3);
  });

  test('the words of progress and of counts', () {
    expect(progressLine(MatterProgress.none), '');
    expect(
      progressLine(const MatterProgress(done: 2, open: 3, overdue: 1)),
      '2 z 5 zrobione · 1 zaległe',
    );
    expect(
      progressLine(const MatterProgress(done: 1, held: 3)),
      '1 z 1 zrobione · 3 czeka, bo sprawa zamknięta',
    );
    expect(miniMattersCount(1), '1 mini sprawa');
    expect(miniMattersCount(3), '3 mini sprawy');
    expect(miniMattersCount(5), '5 mini spraw');
    expect(miniMattersCount(12), '12 mini spraw');
    expect(miniMattersCount(22), '22 mini sprawy');
    expect(
      pathLabel(['Prezenty', 'Prezent dla mamy']),
      'Prezenty › Prezent dla mamy',
    );
  });
}
