import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:pa_core/features/routines/data/routines_commitment_port.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/testing/fake_openings.dart';
import 'package:pa_core/testing/fake_progress.dart';
import 'package:voice_agent/core/providers/recently_opened_provider.dart';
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

Future<_FakeRepo> _pump(WidgetTester tester, TodayView view, {TriagePort? triages, ProgressPort? progress, List<OpenedRow>? opened, ValueChanged<String>? openFile, FakeRoutinesRepository? routines}) async {
  final repo = _FakeRepo(view);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => TodayScreen(field: const Text('FIELD'), openFile: (_, _, path) => openFile?.call(path))),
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
      if (opened != null)
        openingsPortProvider.overrideWithValue(FakeOpenings(rows: opened)),
      if (progress != null) progressPortProvider.overrideWithValue(progress),
      if (routines != null)
        commitmentPortProvider.overrideWithValue(RoutinesCommitmentPort(routines)),
      if (triages != null) triagePortProvider.overrideWithValue(triages),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return repo;
}

class _Triages implements TriagePort {
  final letGoCalls = <(String, String)>[];

  @override
  Future<void> letGo(String id, String text) async =>
      letGoCalls.add((id, text));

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

  testWidgets('To się ruszyło on a triage\'s row reads the day again', (tester) async {
    final triages = _Triages();
    final repo = await _pump(tester, _view(), triages: triages);
    repo.view = TodayView.fromMap(const {'day': '2026-11-15', 'title': 'Po triażu'});
    await tester.tap(find.byKey(const Key('triage-moved-t1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('what-moved-text')), 'wysłałem');
    await tester.pump();
    await tester.tap(find.byKey(const Key('what-moved-save')));
    await tester.pumpAndSettle();
    expect(triages.movedCalls, [('t1', 'wysłałem')]);
    expect(find.text('Podlać kwiaty'), findsNothing);
  });

  group('what moved', () {
    TodayView view() => TodayView.fromMap(const {
          'day': '2026-12-26',
          'title': 'sobota',
          'agenda': {
            'items': [
              {
                'kind': 'task', 'key': 'k', 'routine_id': 'r', 'title': 'Urząd', 'overdue': true,
                'moved': {'line': 'ruszone wczoraj: wniosek'},
              },
            ],
          },
          'matters': {
            'in_progress': 1,
            'items': [
              {'id': 'm', 'title': 'Remont', 'line': '', 'moved': {'line': 'ruszone dziś: farba'}},
            ],
          },
        });

    testWidgets('a late task stays late and says it moved; so does a matter', (tester) async {
      await _pump(tester, view(), progress: FakeProgress());
      expect(find.text('zaległe'), findsOneWidget);
      expect(find.text('ruszone wczoraj: wniosek'), findsOneWidget);
      expect(find.text('ruszone dziś: farba'), findsOneWidget);
      expect(find.text('OSTATNIO RUSZONE'), findsNothing);
    });

    for (final (subject, route) in [
      (MovedSubject.matter, 'MATTER x0'),
      (MovedSubject.commitment, 'ROUTINE x0'),
      (MovedSubject.conversation, 'THREAD /conversation/x0 null'),
    ]) {
      testWidgets('Ostatnio ruszone opens a ${subject.name}', (tester) async {
        await _pump(tester, view(), progress: FakeProgress(rows: [
          for (var i = 0; i < 7; i++)
            MovedRow(subject: subject, id: 'x$i', title: 'S$i', line: 'ruszone dziś'),
        ]));
        await tester.scrollUntilVisible(find.byKey(const Key('moved-more')), 100);
        expect(find.byKey(const Key('moved-x5')), findsNothing);
        await tester.ensureVisible(find.byKey(const Key('moved-more')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('moved-more')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('moved-x5')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('moved-x0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('moved-x0')));
        await tester.pumpAndSettle();
        expect(find.text(route), findsOneWidget);
      });
    }

    testWidgets('an older personal-agent shows no list', (tester) async {
      await _pump(tester, view(),
          progress: FakeProgress()..error = ProgressException('x', unsupported: true));
      expect(find.text('OSTATNIO RUSZONE'), findsNothing);
      expect(find.text('Urząd'), findsOneWidget);
    });
  });

  testWidgets('Ostatnio otwierane opens a matter and a file; a gone one stays '
      'put', (tester) async {
    final files = <String>[];
    await _pump(
      tester,
      _view(),
      openFile: files.add,
      opened: const [
        OpenedRow(kind: OpenedKind.file, id: 'docs/a.md', title: 'a.md'),
        OpenedRow(kind: OpenedKind.matter, id: 'g', title: 'Stara', gone: true),
        OpenedRow(kind: OpenedKind.matter, id: 'x0', title: 'Remont'),
      ],
    );
    for (final id in ['docs/a.md', 'g', 'x0']) {
      final row = find.byKey(Key('opened-$id'));
      await tester.scrollUntilVisible(row, 100);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }
    expect(files, ['docs/a.md']);
    expect(find.text('MATTER x0'), findsOneWidget);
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

  // ADR-CORE-158 of personal-agent: a pinned matter is first on Dziś, with
  // its line of state, apart from the matters in progress; a tap opens it.
  testWidgets('a pinned matter is first, with its line, and opens', (tester) async {
    final view = TodayView.fromMap({
      'day': '2026-11-15',
      'title': 'Niedziela, 15 listopada',
      'matters': {
        'in_progress': 1,
        'items': [{'id': 'm', 'title': 'Remont', 'line': 'czeka na Kasię'}],
        'pinned': [
          {'id': 't', 'title': 'Trening', 'line': 'następny: dzień B, przysiad 62,5 kg', 'line_at': '2026-11-14T19:00:00Z'},
        ],
      },
    });
    await _pump(tester, view);
    expect(find.text('PRZYPIĘTE'), findsOneWidget);
    expect(find.text('następny: dzień B, przysiad 62,5 kg'), findsOneWidget);
    expect(find.text('SPRAWY W TOKU · 1'), findsOneWidget);
    final pinned = tester.getTopLeft(find.text('Trening')).dy;
    expect(pinned, lessThan(tester.getTopLeft(find.text('SPRAWY W TOKU · 1')).dy));
    await tester.tap(find.byKey(const Key('pinned-t')));
    await tester.pumpAndSettle();
    expect(find.text('MATTER t'), findsOneWidget);
  });

  testWidgets('no pinned matter, no block', (tester) async {
    await _pump(tester, _view());
    expect(find.text('PRZYPIĘTE'), findsNothing);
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

  testWidgets('a swipe left on a one-off asks for another day', (tester) async {
    final routines = FakeRoutinesRepository();
    final repo = await _pump(
      tester,
      TodayView.fromMap({
        'day': '2026-11-15',
        'agenda': {
          'items': [
            {
              'kind': 'task',
              'key': 'r:b:2026-11-15',
              'routine_id': 'b',
              'routine_kind': 'one_off',
              'scheduled_for': '2026-11-15',
              'title': 'Kupić farbę',
              'steps': {'done': 1, 'total': 3},
              'skip': {'method': 'POST', 'path': '/api/v1/routines/b/resolve', 'body': {'status': 'skipped'}},
            },
          ],
        },
      }),
      routines: routines,
    );
    expect(find.text('kroki 1 z 3'), findsOneWidget);
    await tester.drag(find.text('Kupić farbę'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(routines.calls, isEmpty);
    await tester.tap(find.byKey(const Key('not-done-in-1')));
    await tester.pumpAndSettle();
    expect(routines.calls.single, startsWith('postpone b '));
    expect(repo.runs, isEmpty, reason: 'the task is not ended');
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
