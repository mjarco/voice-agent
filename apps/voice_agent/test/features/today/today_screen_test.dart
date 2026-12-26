import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:voice_agent/core/widgets/triage_actions.dart';
import 'package:voice_agent/features/today/presentation/today_providers.dart';
import 'package:voice_agent/features/today/presentation/today_screen.dart';

import 'fake_day_story_repository.dart';

class _FakeRepo implements TodayRepository {
  _FakeRepo(this.view);

  TodayView view;
  final runs = <String>[];

  @override
  Future<TodayView> fetchToday() async => view;

  @override
  Future<void> run(TodayAction action) async => runs.add('${action.method} ${action.apiPath} ${action.body?['status'] ?? ''}');
}

TodayView _view({String warning = ''}) => TodayView.fromMap({
      'day': '2026-11-15',
      'title': 'Niedziela, 15 listopada',
      'food': {'has_target': true, 'left_kcal': 540, 'warning': warning, 'line': 'Zostało 540 kcal'},
      'agenda': {
        'items': [
          {
            'kind': 'task',
            'key': 'r:a:2026-11-15',
            'routine_id': 'a',
            'title': 'Podlać kwiaty',
            'done': {'method': 'POST', 'path': '/api/v1/routines/a/resolve', 'body': {'status': 'done'}},
            'skip': {'method': 'POST', 'path': '/api/v1/routines/a/resolve', 'body': {'status': 'skipped'}},
            'undo': {'method': 'DELETE', 'path': '/api/v1/routines/a/resolve?scheduled_for=2026-11-15'},
          },
        ],
        'tasks_open': 1,
      },
      'matters': {'in_progress': 1, 'items': [{'id': 'm', 'title': 'Remont', 'line': 'czeka na Kasię'}]},
      'shopping': {'to_buy': 0, 'line': ''},
    });

Future<_FakeRepo> _pump(WidgetTester tester, TodayView view, {TriagePort? triages}) async {
  final repo = _FakeRepo(view);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => const TodayScreen(field: Text('FIELD'))),
    GoRoute(path: '/agenda', builder: (_, _) => const Text('AGENDA')),
    GoRoute(path: '/routine/:id', builder: (_, s) => Text('ROUTINE ${s.pathParameters['id']}')),
    GoRoute(path: '/matter/:id', builder: (_, s) => Text('MATTER ${s.pathParameters['id']}')),
    GoRoute(path: '/diet', builder: (_, _) => const Text('DIET')),
    GoRoute(path: '/conversation/:id', builder: (_, s) => Text('THREAD ${s.uri} ${s.extra}')),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      todayRepositoryProvider.overrideWithValue(repo),
      dayStoryRepositoryProvider.overrideWithValue(FakeDayStoryRepository()),
      if (triages != null) triagePortProvider.overrideWithValue(triages),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return repo;
}

class _Triages implements TriagePort {
  final movedCalls = <(String, String)>[];

  @override
  Future<void> moved(String id, String text) async => movedCalls.add((id, text));

  TriageReason? postponed;

  @override
  Future<List<Triage>> open() async => const [
        Triage(
          id: 't1', subjectKind: 'matter', subjectId: 'm', title: 'Remont', matterId: 'm',
          routineId: 'a', day: '2026-11-15', slot: '12:30', picked: 'quiet_matter',
          stuckSince: '2026-11-01', open: true,
        ),
      ];

  @override
  Future<Triage> talk(String id) async => (await open()).single;

  @override
  Future<void> postpone(String id,
          {required TriageReason reason, required String text, required DateTime until}) async =>
      postponed = reason;
}

void main() {
  // A2 of the triage: a triage's commitment is marked; the tap opens its
  // talk, the left swipe puts it off with a reason instead of skipping.
  testWidgets('a triage\'s task: the left swipe puts it off with a reason', (tester) async {
    final triages = _Triages();
    final repo = await _pump(tester, _view(), triages: triages);
    expect(find.text('triaż'), findsOneWidget);
    expect(find.textContaining('nic się nie dzieje od'), findsOneWidget);

    await tester.drag(find.text('Podlać kwiaty'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(repo.runs, isEmpty, reason: 'no skip for a triage');
    await tester.tap(find.byKey(const Key('triage-reason-dont_want')));
    await tester.tap(find.byKey(const Key('triage-until-1')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('triage-postpone-send')));
    await tester.pumpAndSettle();
    expect(triages.postponed, TriageReason.dontWant);
    expect(find.text('Podlać kwiaty'), findsNothing, reason: 'put off, the row goes');
  });

  testWidgets('a triage\'s task: the tap opens its talk', (tester) async {
    await _pump(tester, _view(), triages: _Triages());
    await tester.tap(find.text('Podlać kwiaty'));
    await tester.pumpAndSettle();
    expect(find.text('THREAD /conversation/new?matter=m $triageStarter'), findsOneWidget);
  });

  testWidgets('shows the day composed by personal-agent, with the field', (tester) async {
    await _pump(tester, _view());
    expect(find.text('Niedziela, 15 listopada'), findsOneWidget);
    // The number large, its sentence only for a warning (off-roadmap S2 D8).
    expect(find.text('540'), findsOneWidget);
    expect(find.text('Zostało 540 kcal'), findsNothing);
    expect(find.text('Podlać kwiaty'), findsOneWidget);
    expect(find.text('SPRAWY W TOKU · 1'), findsOneWidget);
    expect(find.text('czeka na Kasię'), findsOneWidget);
    expect(find.text('FIELD'), findsOneWidget);
    expect(find.text('ZAKUPY'), findsNothing, reason: 'nothing to buy, no line');
  });

  testWidgets('a swipe right runs done, left runs skip, and Cofnij undoes', (tester) async {
    final repo = await _pump(tester, _view());
    await tester.drag(find.text('Podlać kwiaty'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(repo.runs, ['POST /routines/a/resolve done']);
    expect(find.text('Zrobione: Podlać kwiaty'), findsOneWidget);
    await tester.tap(find.text('Cofnij'));
    await tester.pumpAndSettle();
    expect(repo.runs.last, 'DELETE /routines/a/resolve?scheduled_for=2026-11-15 ');

    await tester.drag(find.text('Podlać kwiaty'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(repo.runs.last, 'POST /routines/a/resolve skipped');
  });

  testWidgets('the snackbar with Cofnij goes away by itself after 10 s', (tester) async {
    final repo = await _pump(tester, _view());
    await tester.drag(find.text('Podlać kwiaty'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Zrobione: Podlać kwiaty'), findsOneWidget);

    await tester.pump(TodayScreen.undoWindow - const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Cofnij'), findsOneWidget, reason: 'still within the window');

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Zrobione: Podlać kwiaty'), findsNothing);
    expect(repo.runs, ['POST /routines/a/resolve done'], reason: 'running out is no undo');
  });

  testWidgets('a tap opens the task and the matter over Dziś', (tester) async {
    await _pump(tester, _view());
    await tester.tap(find.text('Podlać kwiaty'));
    await tester.pumpAndSettle();
    expect(find.text('ROUTINE a'), findsOneWidget);
  });
}
