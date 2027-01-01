import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matter_tree.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/matters/matters_screen.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import '../../app/keys.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

final _today = DateTime(2026, 12, 22, 10);

MatterSummary _m(
  String id,
  String title,
  String status, {
  Map<String, dynamic> more = const {},
}) => MatterSummary.fromMap({
  'id': id,
  'title': title,
  'status': status,
  ...more,
});

Routine _routine(
  String id,
  String name, {
  String? nextDue,
  String? matterId,
  String? matterTitle,
}) => Routine(
  id: id,
  name: name,
  kind: nextDue == null ? RoutineKind.someday : RoutineKind.oneOff,
  dueOn: nextDue,
  nextDue: nextDue,
  status: RoutineStatus.active,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  matterId: matterId,
  matterTitle: matterTitle,
);

FakeMattersRepository _repo() {
  final remont = _m(
    'm1',
    'Remont łazienki',
    'active',
    more: {'next_step': 'Zamówić płytki'},
  );
  final repo = FakeMattersRepository(
    matters: [
      _m('p1', 'Nowy samochód', 'proposed'),
      remont,
      _m(
        'm2',
        'Zwrot do sklepu',
        'waiting',
        more: {'waiting_for': 'odpowiedź sklepu'},
      ),
    ],
    details: {
      'm1': MatterDetail(
        matter: remont,
        timeline: [
          MatterEntry(
            id: 'e1',
            kind: MatterEntryKind.note,
            text: 'Byłem w sklepie',
            createdAt: _today.subtract(const Duration(days: 1)),
          ),
        ],
        links: const [
          MatterLink(
            id: 'l-r1',
            kind: MatterLinkKind.routine,
            targetId: 'r1',
            label: 'Zadzwonić do hydraulika',
          ),
          MatterLink(
            id: 'l-pin',
            kind: MatterLinkKind.pin,
            targetId: 'pin1',
            label: 'Wymiary łazienki',
          ),
        ],
      ),
      'p1': MatterDetail(matter: _m('p1', 'Nowy samochód', 'proposed')),
    },
  );
  repo.tasks['m1'] = [
    _routine('r1', 'Zadzwonić do hydraulika', nextDue: '2026-12-22'),
  ];
  return repo;
}

Future<Widget> _host(
  FakeMattersRepository repo, {
  String? apiBaseUrl = 'http://host:8898/api/v1',
  Widget home = const Scaffold(body: MattersScreen()),
}) async {
  SharedPreferences.setMockInitialValues(
    apiBaseUrl == null ? {} : {'pa_api_base_url': apiBaseUrl},
  );
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      mattersRepositoryProvider.overrideWithValue(repo),
      mattersClockProvider.overrideWithValue(() => _today),
      linkCandidatesProvider.overrideWith(
        (ref) async => (
          routines: [
            _routine('r1', 'Zadzwonić do hydraulika', matterId: 'm1'),
            _routine('r2', 'Kupić fugę'),
            _routine(
              'r3',
              'Przegląd auta',
              matterId: 'm9',
              matterTitle: 'Samochód',
            ),
          ],
          pins: [
            PinSummary(
              recordId: 'pin1',
              pinName: 'Wymiary łazienki',
              createdAt: DateTime(2026),
            ),
            PinSummary(
              recordId: 'pin2',
              pinName: 'Numer do glazurnika',
              createdAt: DateTime(2026),
            ),
          ],
        ),
      ),
    ],
    child: MaterialApp(home: DeskKeys(child: home)),
  );
}

Future<void> _wide(WidgetTester t) async {
  t.view.physicalSize = const Size(1400, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// A tree as A25's PA sends it: "Prezenty" with "Prezent dla mamy" (which
/// holds "Pomysły") and a closed "Kartki", flat, in the server's order.
FakeMattersRepository _treeRepo() {
  Map<String, dynamic> progress(
    int done,
    int open, {
    int overdue = 0,
    Map<String, dynamic>? next,
  }) => {
    'done': done,
    'open': open,
    'overdue': overdue,
    'held': 0,
    'next': next,
  };
  final next = {
    'routine_id': 'r9',
    'name': 'Wybrać prezent',
    'matter_id': 'c1',
    'matter_title': 'Prezent dla mamy',
    'due_on': '2026-12-20',
    'overdue': true,
  };
  return FakeMattersRepository(
    matters: [
      _m(
        'root',
        'Prezenty',
        'active',
        more: {
          'children': ['c1', 'c2'],
          'progress': progress(1, 3, overdue: 1, next: next),
        },
      ),
      _m(
        'c1',
        'Prezent dla mamy',
        'active',
        more: {
          'parent_id': 'root',
          'path': [
            {'id': 'root', 'title': 'Prezenty'},
          ],
          'depth': 1,
          'children': ['g1'],
          'progress': progress(0, 2, overdue: 1, next: next),
        },
      ),
      _m(
        'g1',
        'Pomysły',
        'active',
        more: {
          'parent_id': 'c1',
          'path': [
            {'id': 'root', 'title': 'Prezenty'},
            {'id': 'c1', 'title': 'Prezent dla mamy'},
          ],
          'depth': 2,
        },
      ),
      _m('solo', 'Remont łazienki', 'active'),
      _m(
        'c2',
        'Kartki',
        'closed',
        more: {
          'parent_id': 'root',
          'path': [
            {'id': 'root', 'title': 'Prezenty'},
          ],
          'depth': 1,
          'children': ['g2'],
          'closed_reason': 'last_task',
          'progress': progress(1, 0),
        },
      ),
      _m('g2', 'Znaczki', 'closed', more: {'parent_id': 'c2'}),
    ],
  );
}

void main() {
  testWidgets('⌘N opens a new matter (A24 D3)', (t) async {
    await _wide(t);
    await t.pumpWidget(await _host(_repo()));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.keyN, meta: true);
    expect(find.text('Nowa sprawa'), findsOneWidget);
  });

  group('the tree (A27)', () {
    testWidgets('mini matters stand inside their top-level matter, with the '
        "tree's progress", (t) async {
      await _wide(t);
      await t.pumpWidget(await _host(_treeRepo()));
      await t.pumpAndSettle();
      // Two top-level cards: the mini matters are not cards of their own.
      expect(find.byKey(const Key('matter-row-root')), findsOneWidget);
      expect(find.byKey(const Key('matter-row-solo')), findsOneWidget);
      expect(find.byKey(const Key('matter-row-c1')), findsNothing);
      final card = find.byKey(const Key('matter-row-root'));
      for (final id in ['c1', 'g1', 'c2']) {
        expect(
          find.descendant(
            of: card,
            matching: find.byKey(Key('matter-tree-row-$id')),
          ),
          findsOneWidget,
        );
      }
      // The root counts its whole tree; its next step names the mini matter.
      final row = find.byKey(const Key('matter-row-root'));
      expect(
        find.descendant(of: row, matching: find.text('1 z 4')),
        findsOneWidget,
      );
      // Its own count on a chip, and its mini matter's in the line of it.
      expect(
        find.descendant(of: row, matching: find.text('1 zaległe')),
        findsOneWidget,
      );
      expect(
        find.text('Następne: Wybrać prezent · w: Prezent dla mamy · od 20.12'),
        findsOneWidget,
      );
      // In its own matter the step needs no "w:".
      expect(find.text('Następne: Wybrać prezent · od 20.12'), findsOneWidget);
      // A matter with no commitments shows no progress.
      expect(find.byKey(const Key('matter-progress-solo')), findsNothing);
      // A closed mini matter starts folded: its own mini matter is hidden.
      expect(find.byKey(const Key('matter-tree-row-g2')), findsNothing);
      expect(find.text('1 mini sprawa'), findsOneWidget);
      // "Pomysły" sits below "Prezent dla mamy".
      expect(
        t.getTopLeft(find.text('Pomysły')).dx,
        greaterThan(t.getTopLeft(find.text('Prezent dla mamy')).dx),
      );
    });

    testWidgets('a chevron folds and unfolds, a row opens its page', (t) async {
      await _wide(t);
      final repo = _treeRepo();
      repo.details['g1'] = MatterDetail(matter: repo.matters[2]);
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-tree-fold-c2')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-tree-row-g2')), findsOneWidget);
      await t.tap(find.byKey(const Key('matter-tree-fold-c1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-tree-row-g1')), findsNothing);
      await t.tap(find.byKey(const Key('matter-tree-fold-c1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-tree-row-g1')));
      await t.pumpAndSettle();
      expect(find.byType(MatterPage), findsOneWidget);
    });

    testWidgets('an older server (no parents) gives the flat list', (t) async {
      await _wide(t);
      await t.pumpWidget(await _host(_repo()));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-row-m1')), findsOneWidget);
      expect(find.byKey(const Key('matter-row-m2')), findsOneWidget);
      expect(find.byType(MiniMatterRow), findsNothing);
    });
  });

  group('the list', () {
    testWidgets('unconfigured shows the connect prompt, not the matters', (
      t,
    ) async {
      await t.pumpWidget(await _host(_repo(), apiBaseUrl: null));
      await t.pumpAndSettle();
      expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
      expect(find.text('Remont łazienki'), findsNothing);
    });

    testWidgets('shows the proposals first, then the matters', (t) async {
      await _wide(t);
      await t.pumpWidget(await _host(_repo()));
      await t.pumpAndSettle();
      expect(find.text('Do przejrzenia'), findsOneWidget);
      expect(find.text('Nowy samochód'), findsOneWidget);
      expect(find.text('Następny krok: Zamówić płytki'), findsOneWidget);
      expect(find.text('Czeka na: odpowiedź sklepu'), findsOneWidget);
      // At the top of the right column; what waits is under it.
      expect(
        t.getTopLeft(find.text('Nowy samochód')).dx,
        greaterThan(t.getTopLeft(find.text('Remont łazienki')).dx),
      );
      expect(
        t.getTopLeft(find.text('Nowy samochód')).dy,
        lessThan(t.getTopLeft(find.text('Zwrot do sklepu')).dy),
      );
      // In a narrow window over the matters.
      t.view.physicalSize = const Size(800, 1000);
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Nowy samochód')).dy,
        lessThan(t.getTopLeft(find.text('Remont łazienki')).dy),
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('a branch the owner folded stays folded as the window narrows '
        'and widens (Z13)', (t) async {
      await _wide(t);
      final repo = FakeMattersRepository(
        matters: [
          _m('new', 'Kurs', 'proposed'),
          for (final (id, status) in [('a', 'active'), ('w', 'waiting')]) ...[
            _m(
              id,
              'Sprawa $id',
              status,
              more: {
                'children': ['${id}1'],
              },
            ),
            _m(
              '${id}1',
              'Mini $id',
              'active',
              more: {
                'parent_id': id,
                'children': ['${id}2'],
              },
            ),
            _m(
              '${id}2',
              'Głębiej $id',
              'active',
              more: {'parent_id': '${id}1'},
            ),
          ],
        ],
      );
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      for (final id in ['a', 'w']) {
        expect(find.text('Głębiej $id'), findsOneWidget);
        await t.tap(find.byKey(Key('matter-tree-fold-${id}1')));
      }
      await t.pumpAndSettle();
      for (final width in [800.0, 1400.0]) {
        t.view.physicalSize = Size(width, 1000);
        await t.pumpAndSettle();
        expect(find.text('Mini a'), findsOneWidget);
        expect(find.text('Głębiej a'), findsNothing);
        expect(find.text('Głębiej w'), findsNothing);
      }
    });

    testWidgets('a waiting one with nothing named shows its last entry; its '
        'card says that it waits, its chips are under the name', (t) async {
      await _wide(t);
      final repo = FakeMattersRepository(
        matters: [
          _m(
            'w',
            'Okna',
            'waiting',
            more: {
              'last_entry': 'Wysłałem wymiary',
              'progress': {'done': 1, 'open': 2, 'overdue': 1, 'held': 0},
            },
          ),
        ],
      );
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      expect(find.text('Wysłałem wymiary'), findsOneWidget);
      expect(find.byType(MatterStatusBadge), findsNothing);
      expect(
        t.getTopLeft(find.text('1 zaległe')).dy,
        greaterThan(t.getBottomLeft(find.text('Okna')).dy - 1),
      );
      expect(find.text('1 z 3'), findsOneWidget);
    });

    testWidgets('what stands still is under what moves; the paused and the '
        'closed are folded', (t) async {
      await _wide(t);
      final repo = FakeMattersRepository(
        matters: [
          _m('still', 'Garaż', 'active', more: {'standing_still': true}),
          _m('moves', 'Remont', 'active'),
          // It says nothing itself, but a mini matter of it moved.
          _m(
            'alive',
            'Prezenty',
            'active',
            more: {
              'standing_still': true,
              'moved': {'line': 'ruszone wczoraj: kartki', 'at': '2026-12-21'},
            },
          ),
          _m('off', 'Rower', 'paused'),
          _m('end', 'Kaucja', 'closed'),
        ],
      );
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      double y(String text) => t.getTopLeft(find.text(text)).dy;
      expect(y('Garaż'), greaterThan(y('Stoją w miejscu')));
      expect(y('Remont'), lessThan(y('Stoją w miejscu')));
      expect(y('Prezenty'), lessThan(y('Stoją w miejscu')));
      expect(find.text('Rower'), findsNothing);
      expect(find.text('wstrzymane: 1 · zamknięte: 1'), findsOneWidget);
      // ↓ to the last row, the fold; Enter opens it and ↓ goes on into it.
      for (var i = 0; i < 4; i++) {
        await press(t, LogicalKeyboardKey.arrowDown);
      }
      await press(t, LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Rower'), findsOneWidget);
      expect(find.text('Kaucja'), findsOneWidget);
    });

    testWidgets('a proposal is accepted on its card', (t) async {
      await _wide(t);
      final repo = _repo();
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-accept-closed-p1')));
      await t.pumpAndSettle();
      expect(repo.calls, ['accept p1 closed']);
      expect(find.text('Do przejrzenia'), findsNothing);
    });

    testWidgets('a proposal is dropped after a yes', (t) async {
      await _wide(t);
      final repo = _repo();
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-drop-p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-confirm')));
      await t.pumpAndSettle();
      expect(repo.calls, ['drop p1']);
      expect(find.text('Nowy samochód'), findsNothing);
    });

    testWidgets('Nowa opens a matter and its page', (t) async {
      await _wide(t);
      final repo = _repo();
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matters-new')));
      await t.pumpAndSettle();
      // The button makes the matter: "Utwórz", not "Otwórz".
      expect(
        find.descendant(
          of: find.byKey(const Key('matter-form-save')),
          matching: find.text('Utwórz'),
        ),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('matter-form-save')));
      await t.pump();
      expect(find.text('Sprawa potrzebuje tytułu'), findsOneWidget);
      await t.enterText(find.byKey(const Key('matter-form-title')), 'Wakacje');
      await t.enterText(
        find.byKey(const Key('matter-form-keywords')),
        'urlop lato',
      );
      await t.enterText(
        find.byKey(const Key('matter-form-next-step')),
        'Wybrać termin',
      );
      await t.tap(find.byKey(const Key('matter-form-save')));
      await t.pumpAndSettle();
      expect(repo.calls, ['create Wakacje|urlop lato|Wybrać termin']);
      expect(find.byType(MatterPage), findsOneWidget);
      expect(find.byKey(const Key('matter-title')), findsOneWidget);
      expect(find.text('Wakacje'), findsWidgets);
    });

    testWidgets('a refused title shows the server message', (t) async {
      await _wide(t);
      final repo = _repo()
        ..error = MatterRefusedException(
          'title_taken',
          'Sprawa o tym tytule już istnieje',
        );
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matters-new')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('matter-form-title')),
        'Remont łazienki',
      );
      await t.tap(find.byKey(const Key('matter-form-save')));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Nie udało się otworzyć sprawy: '
          'Sprawa o tym tytule już istnieje',
        ),
        findsOneWidget,
      );
      expect(find.byType(MatterPage), findsNothing);
    });
  });

  group('the page in a tree (A27)', () {
    /// "Prezenty" (root) holds "Prezent dla mamy" (c1), which holds one more.
    FakeMattersRepository treePage() {
      final root = _m(
        'root',
        'Prezenty',
        'active',
        more: {
          'children': ['c1'],
          'progress': {'done': 1, 'open': 2, 'overdue': 0, 'held': 0},
        },
      );
      final c1 = _m(
        'c1',
        'Prezent dla mamy',
        'active',
        more: {
          'parent_id': 'root',
          'path': [
            {'id': 'root', 'title': 'Prezenty'},
          ],
          'depth': 1,
          'children': ['g1'],
          'progress': {
            'done': 0,
            'open': 2,
            'overdue': 0,
            'held': 0,
            'next': {
              'routine_id': 'r1',
              'name': 'Wybrać prezent',
              'matter_id': 'c1',
              'matter_title': 'Prezent dla mamy',
            },
          },
        },
      );
      final repo = FakeMattersRepository(
        matters: [
          root,
          c1,
          _m('g1', 'Pomysły', 'active', more: {'parent_id': 'c1'}),
          _m('other', 'Święta', 'active'),
          _m('done', 'Stare', 'closed'),
        ],
        details: {
          'root': MatterDetail(
            matter: root,
            miniMatters: [c1],
            timeline: const [
              MatterEntry(
                id: 'e1',
                kind: MatterEntryKind.joined,
                text: 'mini matter: Prezent dla mamy',
              ),
            ],
          ),
          'c1': MatterDetail(matter: c1),
        },
      );
      repo.tasks['c1'] = [_routine('r1', 'Wybrać prezent')];
      return repo;
    }

    Future<FakeMattersRepository> open(WidgetTester t, String id) async {
      await _wide(t);
      final repo = treePage();
      await t.pumpWidget(await _host(repo, home: MatterPage(matterId: id)));
      await t.pumpAndSettle();
      return repo;
    }

    testWidgets("a matter lists its mini matters with the tree's progress", (
      t,
    ) async {
      await open(t, 'root');
      final block = find.byKey(const Key('matter-mini-block'));
      expect(block, findsOneWidget);
      // The progress is the matter's own, in its state card (Z9 D1).
      expect(
        find.descendant(of: block, matching: find.text('1 z 3 zrobione')),
        findsNothing,
      );
      expect(find.text('1 z 3 zrobione'), findsOneWidget);
      expect(
        find.descendant(
          of: block,
          matching: find.byKey(const Key('matter-tree-row-c1')),
        ),
        findsOneWidget,
      );
      // Its own mini matter is one level further: counted, not listed.
      expect(find.text('1 mini sprawa'), findsOneWidget);
      // The joining reads in Polish in the history.
      expect(
        find.text('Dołączona mini sprawa: Prezent dla mamy'),
        findsOneWidget,
      );
      // A top-level matter has no path.
      // (Empty, it takes no room: offstage to the default finder.)
      expect(find.byType(MatterPathBar, skipOffstage: false), findsOneWidget);
      expect(find.byKey(const Key('matter-path-root')), findsNothing);
    });

    testWidgets('"Nowa mini sprawa" opens one inside this matter', (t) async {
      final repo = await open(t, 'root');
      await t.tap(find.byKey(const Key('matter-new-mini')));
      await t.pumpAndSettle();
      expect(find.text('Nowa mini sprawa w: Prezenty'), findsOneWidget);
      await t.enterText(find.byKey(const Key('matter-form-title')), 'Kartki');
      await t.tap(find.byKey(const Key('matter-form-save')));
      await t.pumpAndSettle();
      expect(repo.calls, ['create Kartki|| in root']);
      // Still on the matter's page, read again.
      expect(find.byKey(const Key('matter-mini-block')), findsOneWidget);
    });

    testWidgets('⌘N adds a task on the page, ⌘⇧N opens a mini matter; ↓ '
        'Enter opens a mini '
        "matter, then the history's conversations follow (A24 keys)", (
      t,
    ) async {
      final repo = treePage();
      final root = repo.details['root']!;
      repo.details['root'] = MatterDetail(
        matter: root.matter,
        miniMatters: root.miniMatters,
        timeline: root.timeline,
        links: [
          MatterLink(
            id: 'l1',
            kind: MatterLinkKind.conversation,
            targetId: 'conv1',
            label: 'O prezentach',
            createdAt: DateTime(2026, 12, 20),
          ),
        ],
      );
      await _wide(t);
      await t.pumpWidget(
        await _host(repo, home: const MatterPage(matterId: 'root')),
      );
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.keyN, meta: true);
      expect(find.text('Dodaj zadanie'), findsWidgets);
      expect(find.text('Nowa mini sprawa w: Prezenty'), findsNothing);
      await t.tap(find.text('Anuluj'));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.keyN, meta: true, shift: true);
      expect(find.text('Nowa mini sprawa w: Prezenty'), findsOneWidget);
      await t.tap(find.text('Anuluj'));
      await t.pumpAndSettle();
      // The mini matter is the first row of the list, then the history's fold
      // and its conversation: ↓↓↓ Enter opens the conversation.
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(MatterPage), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      await press(t, LogicalKeyboardKey.arrowUp);
      await press(t, LogicalKeyboardKey.arrowUp);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('matter-path-root')), findsOneWidget);
    });

    testWidgets('"Zamknij sprawę" closes after a yes; a closed one opens '
        'again', (t) async {
      final repo = treePage();
      await _wide(t);
      await t.pumpWidget(
        await _host(repo, home: const MatterPage(matterId: 'root')),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-reopen')), findsNothing);
      await t.tap(find.byKey(const Key('matter-close')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-close-dialog')), findsOneWidget);
      await t.tap(find.text('Zamknij'));
      await t.pumpAndSettle();
      expect(repo.calls.last, contains('edit root'));
      expect(repo.calls.last, contains('status=closed'));
      expect(find.byKey(const Key('matter-close')), findsNothing);
      await t.tap(find.byKey(const Key('matter-reopen')));
      await t.pumpAndSettle();
      expect(repo.calls.last, contains('status=active'));
      expect(find.byKey(const Key('matter-close')), findsOneWidget);
    });

    testWidgets('a closed matter takes no ⌘⇧N', (t) async {
      final repo = treePage();
      final c = _m(
        'root',
        'Prezenty',
        'closed',
        more: {
          'children': ['c1'],
          'progress': {'done': 1, 'open': 0, 'overdue': 0, 'held': 2},
        },
      );
      repo.details['root'] = MatterDetail(
        matter: c,
        miniMatters: repo.details['root']!.miniMatters,
      );
      await _wide(t);
      await t.pumpWidget(
        await _host(repo, home: const MatterPage(matterId: 'root')),
      );
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.keyN, meta: true, shift: true);
      expect(find.textContaining('Nowa mini sprawa'), findsNothing);
    });

    testWidgets('a mini matter row opens its page; its path leads back up', (
      t,
    ) async {
      await open(t, 'root');
      await t.tap(find.byKey(const Key('matter-tree-row-c1')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-path-root')), findsOneWidget);
      expect(find.text('Wybrać prezent'), findsWidgets);
      await t.tap(find.byKey(const Key('matter-path-root')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-tree-row-c1')), findsOneWidget);
    });

    testWidgets('"Przenieś do sprawy…" moves a mini matter under another '
        'matter or to the top', (t) async {
      final repo = await open(t, 'c1');
      await t.tap(find.byKey(const Key('matter-move')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-move-dialog')), findsOneWidget);
      // Not itself, not below it, not its parent, not a closed one.
      expect(find.byKey(const Key('matter-move-pick-other')), findsOneWidget);
      for (final id in ['c1', 'g1', 'root', 'done']) {
        expect(find.byKey(Key('matter-move-pick-$id')), findsNothing);
      }
      await t.tap(find.byKey(const Key('matter-move-pick-other')));
      await t.pumpAndSettle();
      expect(repo.calls, ['move c1 to other']);
      expect(find.text('Przeniesiono: Święta'), findsOneWidget);

      await t.tap(find.byKey(const Key('matter-move')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-move-top')));
      await t.pumpAndSettle();
      expect(repo.calls.last, 'move c1 to top');
    });

    testWidgets('a top-level matter cannot go to the top; a refused move '
        'says why', (t) async {
      final repo = await open(t, 'root');
      await t.tap(find.byKey(const Key('matter-move')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-move-top')), findsNothing);
      // Its whole tree is below it: none of it is offered.
      for (final id in ['root', 'c1', 'g1']) {
        expect(find.byKey(Key('matter-move-pick-$id')), findsNothing);
      }
      repo.error = MatterRefusedException(
        'title_taken',
        'Sprawa o tym tytule już istnieje',
      );
      await t.tap(find.byKey(const Key('matter-move-pick-other')));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Nie udało się przenieść sprawy: Sprawa o tym tytule już istnieje',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a task turns into a mini matter in a talk of its matter', (
      t,
    ) async {
      final repo = await open(t, 'c1');
      await t.tap(find.byKey(const Key('matter-task-split-r1')));
      await t.pump();
      final container = ProviderScope.containerOf(
        t.element(find.byType(MatterPage)),
      );
      final talk = container.read(pageRequestProvider)! as TalkPageRequest;
      expect(talk.text, 'Rozbij zadanie „Wybrać prezent” na kroki: ');
      expect(talk.matterId, 'c1');
      expect(talk.matterTitle, 'Prezent dla mamy');
      expect(talk.onClosed, isNotNull);
      // Nothing is written until the owner sends it in the talk.
      expect(repo.calls, isEmpty);
      final before = repo.taskFetches;
      talk.onClosed!();
      await t.pumpAndSettle();
      expect(repo.taskFetches, greaterThan(before));
    });

    testWidgets('a recurring routine is not split', (t) async {
      await _wide(t);
      final repo = treePage();
      repo.tasks['c1'] = [
        Routine(
          id: 'rr',
          name: 'Podlać kwiaty',
          kind: RoutineKind.recurring,
          rrule: 'FREQ=DAILY',
          nextDue: '2026-12-22',
          status: RoutineStatus.active,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ];
      await t.pumpWidget(
        await _host(repo, home: const MatterPage(matterId: 'c1')),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-task-rr')), findsOneWidget);
      expect(find.byKey(const Key('matter-task-split-rr')), findsNothing);
    });

    testWidgets('an older PA (no tree fields) offers no mini matters and no '
        'move', (t) async {
      await _wide(t);
      await t.pumpWidget(
        await _host(_repo(), home: const MatterPage(matterId: 'm1')),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-title')), findsOneWidget);
      expect(find.byKey(const Key('matter-mini-block')), findsNothing);
      expect(find.byKey(const Key('matter-new-mini')), findsNothing);
      expect(find.byKey(const Key('matter-move')), findsNothing);
    });

    testWidgets('a closed matter offers no new mini matter', (t) async {
      await _wide(t);
      final repo = treePage();
      final closed = _m(
        'root',
        'Prezenty',
        'closed',
        more: {
          'closed_reason': 'parent',
          'progress': {'done': 1, 'open': 0, 'overdue': 0, 'held': 2},
        },
      );
      repo.details['root'] = MatterDetail(matter: closed);
      await t.pumpWidget(
        await _host(repo, home: const MatterPage(matterId: 'root')),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-new-mini')), findsNothing);
      // Nor a hint to open one; the status says why it closed.
      expect(find.byKey(const Key('matter-mini-empty')), findsNothing);
      expect(
        find.textContaining('Zamknięta razem ze sprawą wyżej'),
        findsOneWidget,
      );
      expect(
        find.text('1 z 1 zrobione · 2 czeka, bo sprawa zamknięta'),
        findsOneWidget,
      );
    });

    testWidgets('a matter with mini matters is not deleted; PA says why in '
        'Polish', (t) async {
      final repo = await open(t, 'root');
      repo.error = MatterRefusedException(
        'has_mini_matters',
        'matter: has mini matters',
      );
      await t.tap(find.byKey(const Key('matter-delete')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-confirm')));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Nie udało się usunąć sprawy: sprawa ma mini sprawy; najpierw je '
          'przenieś albo usuń',
        ),
        findsOneWidget,
      );
      expect(find.byType(MatterPage), findsOneWidget);
    });
  });

  group('the page', () {
    Future<FakeMattersRepository> open(
      WidgetTester t, [
      String id = 'm1',
    ]) async {
      await _wide(t);
      final repo = _repo();
      await t.pumpWidget(await _host(repo, home: MatterPage(matterId: id)));
      await t.pumpAndSettle();
      return repo;
    }

    testWidgets('shows the state, the agenda, what is joined, the history', (
      t,
    ) async {
      await open(t);
      expect(find.text('Remont łazienki'), findsOneWidget);
      expect(find.text('Zamówić płytki'), findsOneWidget);
      expect(find.byKey(const Key('matter-task-r1')), findsOneWidget);
      expect(find.text('dziś'), findsOneWidget);
      // The joined routine is on the agenda, so only the pin is joined
      // apart, under its own name (Z7 D4).
      expect(find.text('Przypięte'), findsOneWidget);
      expect(find.text('Zakończone i odłożone'), findsNothing);
      expect(find.byKey(const Key('matter-joined-l-pin')), findsOneWidget);
      expect(find.byKey(const Key('matter-joined-l-r1')), findsNothing);
      expect(find.text('Byłem w sklepie'), findsOneWidget);
      expect(find.text('wczoraj'), findsOneWidget);
    });

    testWidgets('the status, the fields and the title are changed', (t) async {
      final repo = await open(t);
      await t.ensureVisible(find.byKey(const Key('matter-status-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-status-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-status-waiting')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('matter-edit-waiting-for')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('matter-text-field')),
        'oferty glazurnika',
      );
      await t.tap(find.byKey(const Key('matter-text-save')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('matter-edit-title')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('matter-text-field')),
        'Remont domu',
      );
      await t.tap(find.byKey(const Key('matter-text-save')));
      await t.pumpAndSettle();

      expect(repo.calls, [
        'edit m1 title=null keywords=null status=waiting next=null waiting=null',
        'edit m1 title=null keywords=null status=null next=null '
            'waiting=oferty glazurnika',
        'edit m1 title=Remont domu keywords=null status=null next=null '
            'waiting=null',
      ]);
      expect(find.text('Remont domu'), findsOneWidget);
      expect(find.text('oferty glazurnika'), findsOneWidget);
    });

    testWidgets('an entry is added, and removed after a yes', (t) async {
      final repo = await open(t);
      await t.tap(find.byKey(const Key('matter-add-entry')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('matter-text-field')),
        'Glazurnik oddzwoni',
      );
      await t.tap(find.byKey(const Key('matter-text-save')));
      await t.pumpAndSettle();
      expect(find.text('Glazurnik oddzwoni'), findsOneWidget);
      expect(
        t
            .widget<ChoiceChip>(
              find.byKey(const Key('matter-story-filter-notes')),
            )
            .selected,
        isTrue,
      );

      await t.tap(find.byKey(const Key('matter-entry-delete-e1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-confirm')));
      await t.pumpAndSettle();
      expect(repo.calls, ['entry m1 Glazurnik oddzwoni', 'delete-entry m1 e1']);
      expect(find.text('Byłem w sklepie'), findsNothing);
    });

    testWidgets("a task's name stops at PA's 120 characters", (t) async {
      final repo = await open(t);
      await t.tap(find.byKey(const Key('matter-add-task')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('matter-task-name')), 'a' * 130);
      await t.pump();
      expect(find.text('120/120'), findsOneWidget);
      await t.tap(find.byKey(const Key('matter-task-save')));
      await t.pumpAndSettle();
      expect(repo.calls.last, contains('a' * 120));
      expect(repo.calls.last, isNot(contains('a' * 121)));
    });

    testWidgets('a task is added with a day, ticked off and undone', (t) async {
      final repo = await open(t);
      await t.tap(find.byKey(const Key('matter-add-task')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('matter-task-name')),
        'Kupić fugę',
      );
      await t.tap(find.byKey(const Key('matter-task-tomorrow')));
      await t.pump();
      await t.tap(find.byKey(const Key('matter-task-save')));
      await t.pumpAndSettle();
      expect(find.text('Kupić fugę'), findsOneWidget);
      expect(find.text('jutro'), findsOneWidget);

      await t.tap(find.byKey(const Key('matter-task-done-r1')));
      await t.pumpAndSettle();
      expect(find.text('Zrobione: Zadzwonić do hydraulika'), findsOneWidget);
      await t.tap(find.byKey(const Key('matter-task-undo')));
      await t.pumpAndSettle();
      expect(repo.calls, [
        'add-task m1 Kupić fugę 2026-12-23',
        'resolve r1 -',
        'unresolve r1 -',
      ]);
    });

    testWidgets('↓ puts the cursor on a task and Space ticks it; Tab is not '
        'taken by the rows (A29)', (t) async {
      final repo = await open(t);
      await press(t, LogicalKeyboardKey.arrowDown);
      final row = find.ancestor(
        of: find.byKey(const Key('matter-task-r1')),
        matching: find.byType(KeyRow),
      );
      expect(row, findsOneWidget);
      expect(t.widget<KeyRow>(row).id, 'task-r1');
      await press(t, LogicalKeyboardKey.space);
      expect(repo.calls, ['resolve r1 -']);
      expect(find.text('Zrobione: Zadzwonić do hydraulika'), findsOneWidget);
    });

    testWidgets('a task is unlinked or archived only after a yes', (t) async {
      final repo = await open(t);
      await t.tap(find.byKey(const Key('matter-task-archive-r1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-cancel')));
      await t.pumpAndSettle();
      expect(repo.calls, isEmpty);

      await t.tap(find.byKey(const Key('matter-task-unlink-r1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-confirm')));
      await t.pumpAndSettle();
      expect(repo.calls, ['unlink m1 l-r1']);
    });

    testWidgets('a pin is joined from the picker; a routine of another matter '
        'cannot be picked', (t) async {
      final repo = await open(t);
      await t.tap(find.byKey(const Key('matter-link')));
      await t.pumpAndSettle();
      // r1 is joined here already; r3 belongs to another matter.
      expect(find.byKey(const Key('matter-link-pick-r1')), findsNothing);
      expect(find.text('w sprawie: Samochód'), findsOneWidget);
      await t.tap(find.byKey(const Key('matter-link-pick-r3')));
      await t.pump();
      expect(find.byKey(const Key('matter-link-dialog')), findsOneWidget);

      await t.tap(find.text('Pinezki'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-link-pick-pin1')), findsNothing);
      await t.enterText(find.byKey(const Key('matter-link-search')), 'glazur');
      await t.pump();
      await t.tap(find.byKey(const Key('matter-link-pick-pin2')));
      await t.pumpAndSettle();
      expect(repo.calls, ['link m1 pin pin2']);
      expect(find.byKey(const Key('matter-joined-l-pin2')), findsOneWidget);
    });

    testWidgets('E edits the matter in one window and saves only what '
        'changed (Z7 D1)', (t) async {
      final repo = await open(t);
      final scope = t.widget<ShortcutScope>(find.byType(ShortcutScope).first);
      scope.onEdit!();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-edit-dialog')), findsOneWidget);
      await t.enterText(
        find.byKey(const Key('matter-edit-form-waiting-for')),
        'wycena',
      );
      await t.tap(find.byKey(const Key('matter-edit-form-save')));
      await t.pumpAndSettle();
      expect(repo.calls, hasLength(1));
      expect(repo.calls.single, contains('wycena'));
      expect(repo.calls.single, isNot(contains('Remont')));

      scope.onEdit!();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-edit-form-save')));
      await t.pumpAndSettle();
      expect(repo.calls, hasLength(1));
    });

    testWidgets('a joined routine off the agenda stays, to be unlinked', (
      t,
    ) async {
      await _wide(t);
      final repo = _repo()..tasks['m1'] = [];
      await t.pumpWidget(
        await _host(repo, home: const MatterPage(matterId: 'm1')),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-joined-l-r1')), findsOneWidget);
      expect(
        find.text('poza agendą: wstrzymane, zakończone albo w archiwum'),
        findsOneWidget,
      );
    });

    testWidgets('a done task is taken back by its tick and opens by a click '
        '(Z15)', (t) async {
      await _wide(t);
      final repo = _repo()
        ..tasks['m1'] = [
          Routine.fromMap({
            'id': 'r1',
            'name': 'Zadzwonić do hydraulika',
            'kind': 'someday',
            'status': 'active',
            'ended': true,
            'resolved': {
              'id': 'o1',
              'routine_id': 'r1',
              'scheduled_for': '2026-11-20',
              'status': 'done',
              'created_at': '2026-11-20T10:00:00Z',
              'updated_at': '2026-11-20T10:00:00Z',
            },
            'created_at': '2026-11-01T10:00:00Z',
            'updated_at': '2026-11-01T10:00:00Z',
          }),
        ];
      await t.pumpWidget(
        await _host(repo, home: const MatterPage(matterId: 'm1')),
      );
      await t.pumpAndSettle();
      expect(find.text('zrobione 2026-11-20'), findsOneWidget);
      expect(find.byKey(const Key('matter-task-r1')), findsNothing);
      final container = ProviderScope.containerOf(
        t.element(find.byType(MatterPage)),
      );
      await t.ensureVisible(find.byKey(const Key('matter-joined-l-r1')));
      await t.tap(find.text('zrobione 2026-11-20'));
      await t.pumpAndSettle();
      expect(
        container.read(pageRequestProvider),
        isA<RoutinePageRequest>().having((r) => r.routineId, 'id', 'r1'),
      );
      (container.read(pageRequestProvider)! as RoutinePageRequest).onClosed!();
      await t.pumpAndSettle();
      expect(
        t
            .state<ShortcutScopeState>(find.byType(ShortcutScope).first)
            .list
            .cursorId,
        'ended-l-r1',
      );
      await t.tap(find.byKey(const Key('matter-ended-undo-r1')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('unresolve r1 -'));
      expect(find.textContaining('Znów do zrobienia'), findsOneWidget);
    });

    testWidgets('a pin is unlinked after a yes', (t) async {
      final repo = await open(t);
      await t.tap(find.byKey(const Key('matter-link-remove-l-pin')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-confirm')));
      await t.pumpAndSettle();
      expect(repo.calls, ['unlink m1 l-pin']);
      expect(find.byKey(const Key('matter-joined-l-pin')), findsNothing);
    });

    testWidgets('a refused link shows the server message', (t) async {
      final repo = await open(t);
      repo.error = MatterRefusedException(
        'link_taken',
        'To jest już dołączone do tej albo innej sprawy',
      );
      await t.tap(find.byKey(const Key('matter-link')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-link-pick-r2')));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Nie udało się dołączyć: '
          'To jest już dołączone do tej albo innej sprawy',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the matter is deleted after a yes and the page closes', (
      t,
    ) async {
      await _wide(t);
      final repo = _repo();
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      await t.tap(find.text('Remont łazienki'));
      await t.pumpAndSettle();
      expect(find.byType(MatterPage), findsOneWidget);
      await t.tap(find.byKey(const Key('matter-delete')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-confirm')));
      await t.pumpAndSettle();
      expect(repo.calls, ['delete m1']);
      expect(find.byType(MatterPage), findsNothing);
      expect(find.text('Remont łazienki'), findsNothing);
    });

    testWidgets('a matter that cannot be read shows the error, and a retry '
        'reads it again', (t) async {
      final repo = await open(t, 'gone');
      expect(t.takeException(), isNull);
      expect(find.byType(SectionError), findsOneWidget);
      expect(find.text('Nie ma takiej sprawy'), findsOneWidget);
      // Only the title and refresh: nothing that needs the matter.
      expect(find.text('Sprawa'), findsOneWidget);
      expect(find.byKey(const Key('matter-edit-title')), findsNothing);
      expect(find.byKey(const Key('matter-delete')), findsNothing);
      final before = repo.fetches;
      await t.tap(find.text('Spróbuj ponownie'));
      await t.pumpAndSettle();
      expect(repo.fetches, before + 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('a proposal is answered on its page; nothing else is offered', (
      t,
    ) async {
      final repo = await open(t, 'p1');
      expect(find.byKey(const Key('matter-add-task')), findsNothing);
      expect(find.byKey(const Key('matter-link')), findsNothing);
      expect(find.byKey(const Key('matter-delete')), findsNothing);
      await t.tap(find.byKey(const Key('matter-accept-p1')));
      await t.pumpAndSettle();
      expect(repo.calls, ['accept p1 active']);
      expect(find.byKey(const Key('matter-add-task')), findsOneWidget);
    });
  });

  testWidgets('E on a row of Sprawy: a refused save keeps the window and the '
      'text, and a list that failed meanwhile loses nothing (Z7 D6)', (
    t,
  ) async {
    final repo = _repo();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    final row = t
        .widgetList<KeyRow>(find.byType(KeyRow))
        .firstWhere((r) => r.id == 'm1');
    row.onEdit!();
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const Key('matter-edit-form-next-step')),
      'Wybrać płytki',
    );
    repo.error = MattersGeneralException('zajęte');
    await t.tap(find.byKey(const Key('matter-edit-form-save')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('matter-edit-form-error')), findsOneWidget);
    expect(find.text('Wybrać płytki'), findsOneWidget);

    repo.fetchError = MattersGeneralException('nie ma sieci');
    ProviderScope.containerOf(
      t.element(find.byType(MattersScreen)),
    ).invalidate(mattersProvider);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('matter-edit-form-save')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('matter-edit-dialog')), findsNothing);
    expect(repo.calls, hasLength(2));
    expect(repo.calls.last, contains('next=Wybrać płytki'));
  });
}
