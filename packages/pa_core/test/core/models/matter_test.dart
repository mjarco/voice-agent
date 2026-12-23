import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';

void main() {
  group('MatterSummary.fromMap', () {
    test('reads every field of the list row', () {
      final m = MatterSummary.fromMap({
        'id': 'm1',
        'title': 'Remont łazienki',
        'keywords': 'łazienka hydraulik',
        'status': 'waiting',
        'next_step': 'zadzwonić',
        'waiting_for': 'wycena',
        'from_matter_id': 'm0',
        'source': 'chat',
        'last_entry': 'hydraulik przyjdzie',
        'last_activity': '2026-11-01T10:00:00Z',
        'standing_still': true,
        'link_count': 3,
        'created_at': '2026-10-01T10:00:00Z',
        'updated_at': '2026-11-01T10:00:00Z',
      });

      expect(m.title, 'Remont łazienki');
      expect(m.keywords, 'łazienka hydraulik');
      expect(m.status, MatterStatus.waiting);
      expect(m.nextStep, 'zadzwonić');
      expect(m.waitingFor, 'wycena');
      expect(m.fromMatterId, 'm0');
      expect(m.lastEntry, 'hydraulik przyjdzie');
      expect(m.lastActivity, DateTime.utc(2026, 11, 1, 10));
      expect(m.standingStill, isTrue);
      expect(m.linkCount, 3);
    });

    test('a missing or malformed optional field is empty, not an error', () {
      final m = MatterSummary.fromMap({
        'id': 'm1',
        'title': 'T',
        'status': 'someday',
        'link_count': '3',
        'last_activity': 'yesterday',
        'standing_still': 'yes',
      });

      expect(m.status, MatterStatus.unknown);
      expect(m.linkCount, 0);
      expect(m.lastActivity, isNull);
      expect(m.standingStill, isFalse);
      expect(m.nextStep, '');
      expect(m.fromMatterId, isNull);
    });

    test('days still count from the last activity, else the last change', () {
      final now = DateTime.utc(2026, 11, 9, 12);
      expect(
        MatterSummary(
          id: 'a',
          title: 'a',
          lastActivity: DateTime.utc(2026, 10, 30, 12),
        ).daysStill(now),
        10,
      );
      expect(
        MatterSummary(
          id: 'a',
          title: 'a',
          updatedAt: DateTime.utc(2026, 11, 7, 12),
        ).daysStill(now),
        2,
      );
      expect(const MatterSummary(id: 'a', title: 'a').daysStill(now), isNull);
    });
  });

  group('MatterDetail.fromMap', () {
    test('reads the timeline and the links', () {
      final d = MatterDetail.fromMap({
        'id': 'm1',
        'title': 'T',
        'status': 'proposed',
        'timeline': [
          {
            'id': 'e1',
            'kind': 'next_step',
            'text': 'kupić płytki',
            'source': 'phone',
            'day': '2026-11-08',
            'created_at': '2026-11-08T09:00:00Z',
          },
          {'kind': 'tick', 'text': 'Podlać kwiaty', 'day': '2026-11-07'},
        ],
        'links': [
          {
            'id': 'l1',
            'kind': 'conversation',
            'target_id': 'c1',
            'from_event_id': 'ev1',
            'label': 'O płytkach',
            'day': '2026-11-02',
            'turns': 4,
            'missing': false,
            'created_at': '2026-11-02T09:00:00Z',
          },
          {'id': 'l2', 'kind': 'pin', 'target_id': 'p1', 'missing': true},
        ],
      });

      expect(d.matter.status, MatterStatus.proposed);
      expect(d.timeline, hasLength(2));
      expect(d.timeline[0].kind, MatterEntryKind.nextStep);
      expect(d.timeline[0].removable, isTrue);
      expect(d.timeline[1].kind, MatterEntryKind.tick);
      expect(d.timeline[1].removable, isFalse);
      expect(d.links[0].kind, MatterLinkKind.conversation);
      expect(d.links[0].turns, 4);
      expect(d.links[0].fromEventId, 'ev1');
      expect(d.links[1].kind, MatterLinkKind.pin);
      expect(d.links[1].missing, isTrue);
      expect(d.links[1].label, '');
    });

    test('a conversation link reads its kept summary (ADR-CORE-140)', () {
      final d = MatterDetail.fromMap({
        'id': 'm1',
        'title': 'T',
        'links': [
          {
            'id': 'l1',
            'kind': 'conversation',
            'target_id': 'c1',
            'summary': {
              'text': ' Ustalono wymianę obu akumulatorów. ',
              'made_at': '2026-12-23T10:00:00Z',
              'turns': 10,
              'current': false,
            },
          },
          {'id': 'l2', 'kind': 'conversation', 'target_id': 'c2'},
          {
            'id': 'l3',
            'kind': 'conversation',
            'target_id': 'c3',
            'summary': {'text': '', 'current': true},
          },
          {'id': 'l4', 'kind': 'conversation', 'target_id': 'c4', 'summary': 'x'},
        ],
      });

      final s = d.links[0].summary!;
      expect(s.text, 'Ustalono wymianę obu akumulatorów.');
      expect(s.madeAt, DateTime.utc(2026, 12, 23, 10));
      expect(s.turns, 10);
      expect(s.current, isFalse);
      // None, an empty text, not a map: no summary.
      expect(d.links[1].summary, isNull);
      expect(d.links[2].summary, isNull);
      expect(d.links[3].summary, isNull);
    });

    test('reads the conversations of the matters below (ADR-CORE-141)', () {
      final d = MatterDetail.fromMap({
        'id': 'm1',
        'title': 'Prezenty',
        'links': [
          {'id': 'l1', 'kind': 'conversation', 'target_id': 'c1'},
        ],
        'mini_matter_conversations': [
          {
            'id': 'l9',
            'kind': 'conversation',
            'target_id': 'c9',
            'label': 'O prezencie dla mamy',
            'turns': 4,
            'missing': false,
            'matter_id': 'm2',
            'matter_title': 'Prezent dla mamy',
            'summary': {'text': 'Wybrano szal.', 'current': true},
          },
        ],
      });

      expect(d.links.single.matterId, isNull);
      final mini = d.miniConversations.single;
      expect(mini.targetId, 'c9');
      expect(mini.matterId, 'm2');
      expect(mini.matterTitle, 'Prezent dla mamy');
      expect(mini.summary!.text, 'Wybrano szal.');
    });

    test('a detail without timeline or links has empty ones', () {
      final d = MatterDetail.fromMap({'id': 'm1', 'title': 'T'});
      expect(d.timeline, isEmpty);
      expect(d.links, isEmpty);
      expect(d.miniConversations, isEmpty);
    });
  });

  group('the tree (ADR-CORE-141)', () {
    test('a mini matter reads its parent, path, children and progress', () {
      final m = MatterSummary.fromMap({
        'id': 'c1',
        'title': 'Prezent dla mamy',
        'status': 'active',
        'parent_id': 'p1',
        'path': [
          {'id': 'p1', 'title': 'Prezenty'},
        ],
        'depth': 1,
        'children': ['g1', 7, 'g2'],
        'tree_last_activity': '2026-12-23T11:33:02Z',
        'progress': {
          'done': 2,
          'open': 3,
          'overdue': 1,
          'held': 0,
          'next': {
            'routine_id': 'r1',
            'name': 'Wybrać prezent',
            'matter_id': 'c1',
            'matter_title': 'Prezent dla mamy',
            'due_on': '2026-12-24',
            'overdue': false,
          },
        },
      });
      expect(m.parentId, 'p1');
      expect(m.isMini, isTrue);
      expect(m.path.single.title, 'Prezenty');
      expect(m.titlePath, ['Prezenty', 'Prezent dla mamy']);
      expect(m.depth, 1);
      expect(m.children, ['g1', 'g2']);
      expect(m.hasTree, isTrue);
      expect(m.treeLastActivity, DateTime.utc(2026, 12, 23, 11, 33, 2));
      expect(m.progress.done, 2);
      expect(m.progress.open, 3);
      expect(m.progress.overdue, 1);
      expect(m.progress.isEmpty, isFalse);
      final next = m.progress.next!;
      expect(next.routineId, 'r1');
      expect(next.name, 'Wybrać prezent');
      expect(next.matterId, 'c1');
      expect(next.dueOn, '2026-12-24');
      expect(next.overdue, isFalse);
    });

    test('an older server reads as a top-level matter with no progress', () {
      final m = MatterSummary.fromMap({'id': 'm1', 'title': 'Remont'});
      expect(m.parentId, isNull);
      expect(m.isMini, isFalse);
      expect(m.path, isEmpty);
      expect(m.titlePath, ['Remont']);
      expect(m.children, isEmpty);
      expect(m.progress.isEmpty, isTrue);
      expect(m.progress.next, isNull);
      expect(m.closedReason, isNull);
      expect(m.hasTree, isFalse);
    });

    test('malformed tree fields read as empty', () {
      final m = MatterSummary.fromMap({
        'id': 'm1',
        'title': 'T',
        'parent_id': '',
        'path': 'x',
        'depth': '1',
        'children': 'x',
        'progress': {'done': 'x', 'next': {'name': 'no ids'}},
        'closed_reason': 'parent',
      });
      expect(m.parentId, isNull);
      expect(m.path, isEmpty);
      expect(m.depth, 0);
      expect(m.children, isEmpty);
      expect(m.progress.done, 0);
      expect(m.progress.next, isNull);
      expect(m.closedReason, 'parent');
    });

    test('a detail reads its mini matters', () {
      final d = MatterDetail.fromMap({
        'id': 'p1',
        'title': 'Prezenty',
        'children': ['c1'],
        'mini_matters': [
          {'id': 'c1', 'title': 'Prezent dla mamy', 'parent_id': 'p1'},
          {'title': 'no id'},
        ],
      });
      expect(d.miniMatters.single.title, 'Prezent dla mamy');
      expect(d.miniMatters.single.parentId, 'p1');
    });

    test('a detail from an older server has no mini matters', () {
      final d = MatterDetail.fromMap({'id': 'm1', 'title': 'T'});
      expect(d.miniMatters, isEmpty);
    });
  });
}
