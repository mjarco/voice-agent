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
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/matters/matters_screen.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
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

void main() {
  testWidgets('⌘N opens a new matter (A24 D3)', (t) async {
    await _wide(t);
    await t.pumpWidget(await _host(_repo()));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.keyN, meta: true);
    expect(find.text('Nowa sprawa'), findsOneWidget);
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
      expect(find.text('DO PRZEJRZENIA'), findsOneWidget);
      expect(find.text('Nowy samochód'), findsOneWidget);
      expect(find.text('Zamówić płytki'), findsOneWidget);
      expect(find.text('Czeka na: odpowiedź sklepu'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Nowy samochód')).dy,
        lessThan(t.getTopLeft(find.text('Remont łazienki')).dy),
      );
    });

    testWidgets('a proposal is accepted on its card', (t) async {
      await _wide(t);
      final repo = _repo();
      await t.pumpWidget(await _host(repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-accept-closed-p1')));
      await t.pumpAndSettle();
      expect(repo.calls, ['accept p1 closed']);
      expect(find.text('DO PRZEJRZENIA'), findsNothing);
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
      // The joined routine is on the agenda, so only the pin is "Dołączone".
      expect(find.byKey(const Key('matter-joined-l-pin')), findsOneWidget);
      expect(find.byKey(const Key('matter-joined-l-r1')), findsNothing);
      expect(find.text('Byłem w sklepie'), findsOneWidget);
      expect(find.text('wczoraj'), findsOneWidget);
    });

    testWidgets('the status, the fields and the title are changed', (t) async {
      final repo = await open(t);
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

      await t.tap(find.byKey(const Key('matter-entry-delete-e1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-confirm')));
      await t.pumpAndSettle();
      expect(repo.calls, ['entry m1 Glazurnik oddzwoni', 'delete-entry m1 e1']);
      expect(find.text('Byłem w sklepie'), findsNothing);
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
        find.text(
          'poza agendą: zrobione, wstrzymane, zakończone albo w archiwum',
        ),
        findsOneWidget,
      );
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
}
