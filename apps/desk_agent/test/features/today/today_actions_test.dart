import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/day_story.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/features/today/domain/day_story_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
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
    {List<PendingUtterance> pending = const [_pending]}) async {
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
    ],
    child: const MaterialApp(home: Scaffold(body: TodayScreen())),
  );
}

void main() {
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

  testWidgets('no evening card when nothing waits', (t) async {
    await t.pumpWidget(await _host(_Today(_view), _Story(), pending: const []));
    await t.pumpAndSettle();
    expect(find.text('Na wieczór'), findsNothing);
  });
}
