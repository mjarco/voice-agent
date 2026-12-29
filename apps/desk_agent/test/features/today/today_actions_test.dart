import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/day_story.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:pa_core/features/today/domain/day_story_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/matter_paths.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/today/today_providers.dart';
import 'package:desk_agent/features/today/today_screen.dart';

class _Tokens implements TokenStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String v) async {}
  @override
  Future<void> delete() async {}
}

class _Today implements TodayRepository {
  _Today(this.view, {this.fail = false});
  final TodayView view;
  final bool fail;
  final runs = <TodayAction>[];
  int fetches = 0;
  @override
  Future<TodayView> fetchToday() async {
    fetches++;
    return view;
  }

  @override
  Future<void> run(TodayAction action) async {
    runs.add(action);
    if (fail) throw TodayException('409 already resolved');
  }
}

class _Story implements DayStoryRepository {
  final settled = <(String, int?)>[];
  @override
  Future<DayStory> fetch(String day, {bool narrate = true}) async =>
      throw UnimplementedError();
  @override
  Future<void> settle(String id, int? guess) async => settled.add((id, guess));
}

/// The day's agenda Dziś reads for the tasks' matters (A23).
class _Agenda implements AgendaRepository {
  _Agenda({this.rows = const [], this.fail = false});
  final List<Map<String, dynamic>> rows;
  final bool fail;
  final days = <String>[];

  @override
  Future<AgendaResponse> fetchAgenda(String date) async {
    days.add(date);
    if (fail) throw AgendaException('no agenda');
    return AgendaResponse.fromMap({
      'date': date,
      'granularity': 'day',
      'from': date,
      'to': date,
      'routine_items': rows,
    });
  }

  @override
  Future<CachedAgenda?> getCachedAgenda(String date) async => null;
  @override
  Future<void> cacheAgenda(String date, AgendaResponse response) async {}
  @override
  Future<void> refreshCalendars() async {}
  @override
  Future<void> resolveOccurrence(String routineId, OccurrenceStatus status,
      {String? scheduledFor}) async {}
  @override
  Future<void> unresolveOccurrence(String routineId,
      {String? scheduledFor}) async {}
}

final _view = TodayView.fromMap({
  'day': '2026-12-22',
  'title': '',
  'agenda': {
    'items': [
      {
        'kind': 'task',
        'title': 'Zapłacić rachunek',
        'key': 'r1',
        'routine_id': 'r1',
        'done': {
          'method': 'POST',
          'path': '/routines/r1/resolve',
          'body': {'status': 'done'},
        },
        'skip': {
          'method': 'POST',
          'path': '/routines/r1/resolve',
          'body': {'status': 'skipped'},
        },
      },
      {
        'kind': 'task',
        'title': 'Leki',
        'key': 'r2',
        'routine_id': 'r2',
        'steps': {'done': 2, 'total': 5},
        'done': {
          'method': 'POST',
          'path': '/routines/r2/resolve',
          'body': {'status': 'done'},
        },
        'undo': {'method': 'DELETE', 'path': '/routines/r2/resolve'},
      },
    ],
  },
});

const _triage = Triage(
  id: 't1',
  subjectKind: 'task',
  subjectId: 'r1',
  title: 'Zapłacić rachunek',
  matterId: 'm1',
  routineId: 'r1',
  day: '2026-12-22',
  slot: '18:00',
  picked: 'late_task',
  stuckSince: '2026-12-10',
  open: true,
);

const _pending = PendingUtterance(
  id: 'p1',
  said: 'kupić baterie',
  day: '2026-12-22',
  at: '09:10',
  guesses: ['Do zakupów', 'Zadanie'],
);

Future<Widget> _host(_Today today, _Story story,
    {List<PendingUtterance> pending = const [_pending],
    _Agenda? agenda,
    Map<String, List<String>> paths = const {},
    bool keys = false}) async {
  SharedPreferences.setMockInitialValues({'pa_api_base_url': 'http://pa'});
  final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(), tokenStore: _Tokens());
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      todayRepositoryProvider.overrideWithValue(today),
      dayStoryRepositoryProvider.overrideWithValue(story),
      openTriagesProvider.overrideWith((_) async => {'r1': _triage}),
      eveningPendingProvider.overrideWith((_) async => pending),
      todayAgendaRepositoryProvider.overrideWithValue(agenda ?? _Agenda()),
      matterPathsProvider.overrideWith((_) async => paths),
    ],
    child: MaterialApp(
      home: keys
          ? const DeskKeys(child: Scaffold(body: TodayScreen()))
          : const Scaffold(body: TodayScreen()),
    ),
  );
}

/// The keys of the widgets around the focused node, nearest first.
List<Key> _focusedKeys() {
  final keys = <Key>[];
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
    if (e.widget.key != null) keys.add(e.widget.key!);
    return true;
  });
  return keys;
}

void main() {
  testWidgets('a task with steps says how far it is (Z5)', (t) async {
    await t.pumpWidget(await _host(_Today(_view), _Story()));
    await t.pumpAndSettle();
    expect(find.text('kroki 2 z 5'), findsOneWidget);
    expect(find.textContaining('kroki'), findsOneWidget);
  });

  testWidgets('done and skip send the calls the day view carries', (t) async {
    final today = _Today(_view);
    await t.pumpWidget(await _host(today, _Story()));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('today-done-r1')));
    await t.pumpAndSettle();
    expect(today.runs.single.path, '/routines/r1/resolve');
    expect(today.runs.single.body, {'status': 'done'});
    expect(today.fetches, 2, reason: 'the day is read again');

    await t.tap(find.byKey(const Key('today-skip-r1')));
    await t.pumpAndSettle();
    expect(today.runs.last.body, {'status': 'skipped'});
  });

  testWidgets('Cofnij in the snackbar sends the view\'s undo', (t) async {
    final today = _Today(_view);
    await t.pumpWidget(await _host(today, _Story()));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('today-done-r2')));
    await t.pumpAndSettle();
    expect(find.text('Zrobione: Leki'), findsOneWidget);
    await t.tap(find.text('Cofnij'));
    await t.pumpAndSettle();
    expect(today.runs.map((a) => a.method), ['POST', 'DELETE']);
  });

  testWidgets('a refused call is a snackbar', (t) async {
    await t.pumpWidget(await _host(_Today(_view, fail: true), _Story()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('today-done-r1')));
    await t.pumpAndSettle();
    expect(find.textContaining('Nie odhaczono'), findsOneWidget);
  });

  testWidgets('an open triage shows its buttons on the row', (t) async {
    await t.pumpWidget(await _host(_Today(_view), _Story()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('triage-talk-t1')), findsOneWidget);
    expect(find.byKey(const Key('triage-postpone-t1')), findsOneWidget);
    expect(find.textContaining('zadanie zaległe'), findsOneWidget);
  });

  testWidgets('the evening card settles with a guess or Nic', (t) async {
    final story = _Story();
    await t.pumpWidget(await _host(_Today(_view), story));
    await t.pumpAndSettle();
    expect(find.text('Na wieczór'), findsOneWidget);

    await t.tap(find.byKey(const Key('pending-p1-1')));
    await t.pumpAndSettle();
    expect(story.settled.single, ('p1', 1));

    await t.tap(find.byKey(const Key('pending-p1-none')));
    await t.pumpAndSettle();
    expect(story.settled.last, ('p1', null));
  });

  testWidgets('↓ walks the agenda, then the evening\'s words; Tab on a row '
      'goes round its buttons, the triage\'s too (A28 D5)', (t) async {
    await t.pumpWidget(await _host(_Today(_view), _Story(), keys: true));
    await t.pumpAndSettle();
    Future<void> key(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }

    // No cursor: the first Tab puts it on the first row and presses none
    // of its buttons (A29).
    await key(LogicalKeyboardKey.tab);
    expect(_focusedKeys(), isNot(contains(const Key('today-done-r1'))));

    final seen = <Key>{};
    for (var i = 0; i < 6; i++) {
      await key(LogicalKeyboardKey.tab);
      seen.addAll(_focusedKeys());
    }
    expect(seen, containsAll(const [
      Key('today-done-r1'),
      Key('today-skip-r1'),
      Key('triage-talk-t1'),
      Key('triage-postpone-t1'),
    ]));
    expect(seen, isNot(contains(const Key('today-done-r2'))));

    // ↓ twice more: past Leki to the words for the evening.
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.tab);
    expect(_focusedKeys(), contains(const Key('pending-p1-0')));
  });

  testWidgets('two all-day meetings (no key from PA): ↓ marks one row at a '
      'time and walks past them to the task (owner, 0.23.0)', (t) async {
    final view = TodayView.fromMap({
      'day': '2026-12-23',
      'title': '',
      'agenda': {
        'items': [
          {'kind': 'meeting', 'title': 'świąteczny urlop ojca',
            'time': 'cały dzień', 'all_day': true},
          {'kind': 'meeting', 'title': 'Poland Office Closed - Day Off',
            'time': 'cały dzień', 'all_day': true},
          {'kind': 'task', 'title': 'Leki', 'key': 'r2', 'routine_id': 'r2'},
        ],
      },
    });
    await t.pumpWidget(await _host(_Today(view), _Story(), keys: true));
    await t.pumpAndSettle();
    final list =
        KeyListScope.maybeOf(t.element(find.text('świąteczny urlop ojca')))!;
    List<String> marked() => [
          for (final r in t.stateList<KeyRowState>(find.byType(KeyRow)))
            if (identical(list.current, r)) r.widget.id,
        ];

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(marked(), hasLength(1));
    expect(list.current!.widget.index, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(list.current!.widget.index, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(list.current!.widget.id, 'item-r2');
  });

  testWidgets('pinned rows come first for the keys: ↓ marks the pinned '
      'matter, then the agenda; Enter opens the matter (ADR-NET-012)', (t) async {
    final view = TodayView.fromMap({
      'day': '2026-12-26',
      'title': '',
      'agenda': {
        'items': [
          {'kind': 'task', 'title': 'Leki', 'key': 'r2', 'routine_id': 'r2'},
        ],
      },
      'matters': {
        'pinned': [
          {'id': 't', 'title': 'Trening', 'line': 'następny: dzień A'},
        ],
      },
    });
    await t.pumpWidget(await _host(_Today(view), _Story(), keys: true));
    await t.pumpAndSettle();
    final list = KeyListScope.maybeOf(t.element(find.text('Trening')))!;

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(list.current!.widget.id, 'pinned-t');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(list.current!.widget.id, 'item-r2');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    final container =
        ProviderScope.containerOf(t.element(find.byType(TodayScreen)));
    expect((container.read(pageRequestProvider)! as MatterPageRequest).matterId,
        't');
  });

  testWidgets('no evening card when nothing waits', (t) async {
    await t.pumpWidget(await _host(_Today(_view), _Story(), pending: const []));
    await t.pumpAndSettle();
    expect(find.text('Na wieczór'), findsNothing);
  });

  testWidgets('a task in a matter shows its title, read from the day\'s '
      'agenda; a click asks for its page (A23)', (t) async {
    final agenda = _Agenda(rows: [
      {
        'routine_id': 'r1',
        'routine_name': 'Zapłacić rachunek',
        'kind': 'one_off',
        'scheduled_for': '2026-12-22',
        'overdue': false,
        'matter': {'id': 'm1', 'title': 'Rachunki domowe'},
      },
      {
        'routine_id': 'r2',
        'routine_name': 'Leki',
        'kind': 'recurring',
        'scheduled_for': '2026-12-22',
        'overdue': false,
      },
    ]);
    await t.pumpWidget(await _host(_Today(_view), _Story(), agenda: agenda));
    await t.pumpAndSettle();

    // The agenda of the view's day; the link only on the task in a matter.
    expect(agenda.days, ['2026-12-22']);
    expect(find.byKey(const Key('today-matter-r1')), findsOneWidget);
    expect(find.text('Rachunki domowe'), findsOneWidget);
    expect(find.byKey(const Key('today-matter-r2')), findsNothing);

    await t.tap(find.text('Rachunki domowe'));
    await t.pump();
    final container =
        ProviderScope.containerOf(t.element(find.byType(TodayScreen)));
    final request = container.read(pageRequestProvider);
    expect((request! as MatterPageRequest).matterId, 'm1');

    // Porozmawiaj: in the task's matter, or general for the other.
    await t.tap(find.byKey(const Key('today-talk-r1')));
    await t.pump();
    var talk = container.read(pageRequestProvider)! as TalkPageRequest;
    expect(talk.text, 'O zadaniu „Zapłacić rachunek”: ');
    expect(talk.matterId, 'm1');
    await t.tap(find.byKey(const Key('today-talk-r2')));
    await t.pump();
    talk = container.read(pageRequestProvider)! as TalkPageRequest;
    expect(talk.text, 'O zadaniu „Leki”: ');
    expect(talk.matterId, isNull);

    // A done task reads the day again, and its matters with it.
    await t.tap(find.byKey(const Key('today-done-r2')));
    await t.pumpAndSettle();
    expect(agenda.days, hasLength(2));
  });

  testWidgets('no agenda, no matters: the day still shows (A23)', (t) async {
    await t.pumpWidget(await _host(_Today(_view), _Story(),
        agenda: _Agenda(fail: true)));
    await t.pumpAndSettle();
    expect(find.text('Zapłacić rachunek'), findsOneWidget);
    expect(find.byTooltip('Otwórz sprawę'), findsNothing);
  });

  testWidgets('a task in a mini matter shows its path (A27)', (t) async {
    final agenda = _Agenda(rows: [
      {
        'routine_id': 'r1',
        'routine_name': 'Zapłacić rachunek',
        'kind': 'one_off',
        'scheduled_for': '2026-12-22',
        'overdue': false,
        'matter': {'id': 'm1', 'title': 'Rachunki domowe'},
      },
    ]);
    await t.pumpWidget(await _host(_Today(_view), _Story(),
        agenda: agenda,
        paths: {
          'm1': ['Dom', 'Rachunki domowe'],
        }));
    await t.pumpAndSettle();
    expect(find.text('Dom › Rachunki domowe'), findsOneWidget);
    expect(find.text('Rachunki domowe'), findsNothing);
  });

  testWidgets('the next step of a matter is a hint with its path (A27)',
      (t) async {
    final view = TodayView.fromMap({
      'day': '2026-12-22',
      'agenda': {'items': []},
      'next_step': {
        'routine_id': 'r9',
        'title': 'Wybrać prezent',
        'matter_id': 'c1',
        'matter_title': 'Prezent dla mamy',
        'path': ['Prezenty', 'Prezent dla mamy'],
        'due_on': '2026-12-24',
        'line': 'Następny krok w sprawie Prezenty › Prezent dla mamy: '
            'Wybrać prezent',
      },
    });
    await t.pumpWidget(await _host(_Today(view), _Story(), pending: const []));
    await t.pumpAndSettle();
    expect(find.text('Następny krok'), findsOneWidget);
    expect(find.byKey(const Key('today-next-step')), findsOneWidget);
    expect(find.text('Wybrać prezent'), findsOneWidget);
    expect(find.text('na 24.12'), findsOneWidget);
    expect(find.text('Prezenty › Prezent dla mamy'), findsOneWidget);

    final container =
        ProviderScope.containerOf(t.element(find.byType(TodayScreen)));
    await t.tap(find.text('Prezenty › Prezent dla mamy'));
    await t.pump();
    expect(
      (container.read(pageRequestProvider)! as MatterPageRequest).matterId,
      'c1',
    );
    await t.tap(find.byKey(const Key('today-next-step-talk')));
    await t.pump();
    final talk = container.read(pageRequestProvider)! as TalkPageRequest;
    expect(talk.text, 'O zadaniu „Wybrać prezent”: ');
    expect(talk.matterId, 'c1');
    // A click on the row opens the matter, as Enter does (owner, 2026-12-26).
    await t.tap(find.text('Wybrać prezent'));
    await t.pump();
    expect(
      (container.read(pageRequestProvider)! as MatterPageRequest).matterId,
      'c1',
    );
  });

  testWidgets('no next step from PA (or an older one): no hint', (t) async {
    await t.pumpWidget(await _host(_Today(_view), _Story()));
    await t.pumpAndSettle();
    expect(find.text('Następny krok'), findsNothing);
    expect(find.byKey(const Key('today-next-step')), findsNothing);
  });

  testWidgets('a click on a task asks for its page, a meeting has none '
      '(Z3 D2)', (t) async {
    final view = TodayView.fromMap({
      'day': '2026-12-28',
      'title': '',
      'agenda': {
        'items': [
          {'kind': 'meeting', 'title': 'Spotkanie', 'time': '10:00'},
          {'kind': 'task', 'title': 'Leki', 'key': 'r2', 'routine_id': 'r2'},
        ],
      },
    });
    await t.pumpWidget(await _host(_Today(view), _Story(), pending: const []));
    await t.pumpAndSettle();
    final c = ProviderScope.containerOf(t.element(find.byType(TodayScreen)));
    await t.tap(find.text('Spotkanie'));
    expect(c.read(pageRequestProvider), isNull);
    await t.tap(find.text('Leki'));
    final asked = c.read(pageRequestProvider);
    expect(asked, isA<RoutinePageRequest>());
    expect((asked! as RoutinePageRequest).routineId, 'r2');
  });

  testWidgets('the food and shopping cards open their sections by a click '
      'and by Enter (Z3 D2)', (t) async {
    final view = TodayView.fromMap({
      'day': '2026-12-28',
      'title': '',
      'food': {'line': 'Zostało 540 kcal'},
      'shopping': {'to_buy': 3, 'line': '3 rzeczy do kupienia'},
    });
    await t.pumpWidget(
      await _host(_Today(view), _Story(), pending: const [], keys: true),
    );
    await t.pumpAndSettle();
    final c = ProviderScope.containerOf(t.element(find.byType(TodayScreen)));
    DeskSection shown() => c.read(selectedSectionProvider);
    void back() =>
        c.read(selectedSectionProvider.notifier).state = DeskSection.dzis;

    await t.tap(find.text('Zostało 540 kcal'));
    expect(shown(), DeskSection.jedzenie);
    back();
    await t.tap(find.text('Zakupy'));
    expect(shown(), DeskSection.zakupy);
    back();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(shown(), DeskSection.jedzenie);
    back();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(shown(), DeskSection.zakupy);
  });
}
