import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:pa_core/testing/fake_progress.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/today/today_providers.dart';
import 'package:desk_agent/features/today/today_screen.dart';

import '../../app/keys.dart';

class _Tokens implements TokenStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String v) async {}
  @override
  Future<void> delete() async {}
}

class _Today implements TodayRepository {
  int fetches = 0;
  @override
  Future<TodayView> fetchToday() async {
    fetches++;
    return TodayView.fromMap(const {
      'day': '2026-12-26',
      'title': 'sobota 26.12',
      'agenda': {
        'items': [
          {
            'kind': 'task',
            'title': 'Zadzwonić do urzędu',
            'key': 'k1',
            'routine_id': 'r1',
            'overdue': true,
            'note': 'zaległe',
            'moved': {'line': 'ruszone wczoraj: wysłałem wniosek'},
          },
        ],
      },
      'matters': {
        'items': [
          {
            'id': 'm1',
            'title': 'Remont',
            'line': 'czeka na Kasię',
            'moved': {'line': 'ruszone dziś: kupiłem farbę'},
          },
        ],
      },
    });
  }

  @override
  Future<void> run(TodayAction action) async {}
}

class _Chats implements ChatRepository {
  @override
  Future<List<Conversation>> listConversations() async => [
    Conversation(
      conversationId: 'c1',
      sessionId: 's1',
      status: ConversationStatus.open,
      createdAt: DateTime(2026, 12, 26),
      eventCount: 2,
      firstMessagePreview: 'O pralce',
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}

Future<ProviderContainer> _pump(
  WidgetTester t,
  FakeProgress progress,
  Widget home, [
  List<Override> more = const [],
]) async {
  SharedPreferences.setMockInitialValues({
    'pa_api_base_url': 'http://host:8898/api/v1',
  });
  t.view.physicalSize = const Size(1400, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(
    overrides: [
      foldOpenProvider('today-recent').overrideWith((_) => true),
      deskConfigServiceProvider.overrideWithValue(
        DeskConfigService(
          prefs: await SharedPreferences.getInstance(),
          tokenStore: _Tokens(),
        ),
      ),
      deskProgressPortProvider.overrideWithValue(progress),
      openTriagesProvider.overrideWith((ref) async => const {}),
      ...more,
    ],
  );
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        // The page on its section's navigator, where ⌘L looks for fields.
        home: DeskKeys(
          child: Navigator(
            key: c.read(sectionNavigatorKeysProvider)[DeskSection.dzis],
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => Scaffold(body: home),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return c;
}

MovedRow _row(MovedSubject s, String id, String title) =>
    MovedRow(subject: s, id: id, title: title, line: 'ruszone dziś: $title');

void main() {
  group('Dziś', () {
    List<Override> today(_Today repo) => [
      todayRepositoryProvider.overrideWithValue(repo),
      eveningPendingProvider.overrideWith((ref) async => const []),
      todayMattersProvider.overrideWith((ref) async => const {}),
      chatRepositoryProvider.overrideWithValue(_Chats()),
    ];

    testWidgets('a late task keeps its term and says it moved; so does a '
        'matter', (t) async {
      await _pump(t, FakeProgress(), const TodayScreen(), today(_Today()));
      expect(find.text('zaległe'), findsOneWidget);
      expect(find.text('ruszone wczoraj: wysłałem wniosek'), findsOneWidget);
      expect(find.text('ruszone dziś: kupiłem farbę'), findsOneWidget);
      expect(find.text('Ostatnio ruszone'), findsNothing);
    });

    testWidgets('Ostatnio ruszone opens each kind by keys, five at first', (
      t,
    ) async {
      final progress = FakeProgress(
        rows: [
          _row(MovedSubject.commitment, 'r7', 'Paczka'),
          _row(MovedSubject.conversation, 'c1', 'O pralce'),
          for (var i = 0; i < 5; i++) _row(MovedSubject.matter, 'x$i', 'S$i'),
        ],
      );
      final c = await _pump(t, progress, const TodayScreen(), today(_Today()));
      expect(find.text('Ostatnio ruszone'), findsOneWidget);
      expect(find.byKey(const Key('moved-x2')), findsOneWidget);
      expect(find.byKey(const Key('moved-x3')), findsNothing);

      // The task, the food (Z3 D2), the matter, the shopping and the fold,
      // then the card's rows.
      for (var i = 0; i < 6; i++) {
        await press(t, LogicalKeyboardKey.arrowDown);
      }
      await press(t, LogicalKeyboardKey.enter);
      expect((c.read(pageRequestProvider)! as RoutinePageRequest).routineId, 'r7');
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
      expect(
        (c.read(pageRequestProvider)! as ConversationPageRequest)
            .conversation
            .sessionId,
        's1',
      );
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
      expect((c.read(pageRequestProvider)! as MatterPageRequest).matterId, 'x0');
      for (var i = 0; i < 3; i++) {
        await press(t, LogicalKeyboardKey.arrowDown);
      }
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('moved-x4')), findsOneWidget);
      expect(find.byKey(const Key('moved-more')), findsNothing);
    });

    testWidgets('an older personal-agent shows no card', (t) async {
      final progress = FakeProgress()
        ..error = ProgressException('Not Found', unsupported: true);
      await _pump(t, progress, const TodayScreen(), today(_Today()));
      expect(find.text('Ostatnio ruszone'), findsNothing);
      expect(find.text('Zadzwonić do urzędu'), findsOneWidget);
    });
  });

  group('a commitment', () {
    final repo = FakeRoutinesRepository()
      ..detail = sampleRoutine(id: 'r1', name: 'Leki');
    List<Override> routines() => [
      routinesRepositoryProvider.overrideWithValue(repo),
      routinesClockProvider.overrideWithValue(() => DateTime(2026, 12, 26, 10)),
    ];
    const page = RoutineDetailScreen(routineId: 'r1');

    testWidgets('⌘L, the sentence, Enter; Cofnij takes it back', (t) async {
      final progress = FakeProgress();
      await _pump(t, progress, page, routines());
      await press(t, LogicalKeyboardKey.keyL, meta: true);
      t.testTextInput.enterText(' odebrałem receptę ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(progress.calls, ['commitment r1: odebrałem receptę']);
      expect(find.byKey(const Key('progress-p1')), findsOneWidget);
      expect(
        t
            .widget<TextField>(find.byKey(const Key('progress-text')))
            .controller!
            .text,
        isEmpty,
      );
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(progress.calls.last, 'undo commitment r1 p1');
      expect(find.byKey(const Key('progress-p1')), findsNothing);
    });

    testWidgets('typed and not sent, it is there after the page is left', (
      t,
    ) async {
      final shown = ValueNotifier(true);
      await _pump(
        t,
        FakeProgress(),
        ValueListenableBuilder(
          valueListenable: shown,
          builder: (_, on, _) => on ? page : const SizedBox(),
        ),
        routines(),
      );
      await t.enterText(find.byKey(const Key('progress-text')), 'dzwoni');
      shown.value = false;
      await t.pumpAndSettle();
      shown.value = true;
      await t.pumpAndSettle();
      expect(find.text('dzwoni'), findsOneWidget);
    });

    testWidgets('a refused sentence stays in the field', (t) async {
      final progress = FakeProgress();
      await _pump(t, progress, page, routines());
      progress.error = ProgressException('offline');
      await t.enterText(find.byKey(const Key('progress-text')), 'zrobione');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Nie zapisano: offline'), findsOneWidget);
      expect(find.text('zrobione'), findsOneWidget);
    });

    testWidgets('on a triage\'s own commitment it closes the triage', (t) async {
      final progress = FakeProgress()..triageRoutines = {'r1'};
      await _pump(t, progress, page, routines());
      await t.enterText(find.byKey(const Key('progress-text')), 'wysłane');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Zapisane, triaż zamknięty'), findsOneWidget);
      expect(find.text('Cofnij'), findsNothing);
    });

    testWidgets('an older personal-agent shows no field', (t) async {
      final progress = FakeProgress()
        ..error = ProgressException('Not Found', unsupported: true);
      await _pump(t, progress, page, routines());
      expect(find.byKey(const Key('progress-text')), findsNothing);
      expect(find.byKey(const Key('routine-archive')), findsOneWidget);
    });
  });

  group('a matter', () {
    Future<FakeProgress> open(WidgetTester t, String status) async {
      final m = MatterSummary.fromMap({
        'id': 'm1',
        'title': 'Remont',
        'status': status,
        'moved': const {'line': 'ruszone dziś: kupiłem farbę'},
      });
      final progress = FakeProgress();
      await _pump(t, progress, const MatterPage(matterId: 'm1'), [
        mattersRepositoryProvider.overrideWithValue(
          FakeMattersRepository(
            matters: [m],
            details: {'m1': MatterDetail(matter: m)},
          ),
        ),
        matterTasksProvider.overrideWith((ref, id) async => const []),
      ]);
      return progress;
    }

    testWidgets('the sentence is its note, with Cofnij', (t) async {
      final progress = await open(t, 'active');
      expect(find.text('dziś: kupiłem farbę'), findsOneWidget);
      await press(t, LogicalKeyboardKey.keyL, meta: true);
      t.testTextInput.enterText('umówiłem malarza');
      // Enter makes a new line there (Z16).
      await press(t, LogicalKeyboardKey.enter);
      await t.testTextInput.receiveAction(TextInputAction.newline);
      await t.pumpAndSettle();
      expect(progress.calls, isEmpty);
      await press(t, LogicalKeyboardKey.enter, meta: true);
      await t.pumpAndSettle();
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(progress.calls, [
        'matter m1: umówiłem malarza',
        'undo matter m1 e1',
      ]);
    });

    testWidgets('a proposed one takes no sentence', (t) async {
      await open(t, 'proposed');
      expect(find.byKey(const Key('progress-text')), findsNothing);
    });
  });

  for (final kept in [true, false]) {
    testWidgets('what is typed while PA answers stays (kept: $kept)',
        (t) async {
      final gate = Completer<bool>();
      await _pump(t, FakeProgress(), ProgressField(onSay: (_) => gate.future));
      final field = find.byType(TextField);
      await t.enterText(field, 'pierwsze');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.enterText(field, 'drugie');
      gate.complete(kept);
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(field).controller!.text,
        kept ? 'drugie' : 'pierwsze drugie',
      );
    });
  }

  testWidgets('the page of a task shows the file chosen under its files', (
    t,
  ) async {
    const owner = CommitmentFilesOwner('r1');
    final files = FakeFilesRepository(
      files: {'matters/r1/a.md': '# Pierwsza', 'matters/r1/b.md': '# Druga'},
    )..ownerFolders[owner] = 'matters/r1';
    t.view.physicalSize = const Size(1200, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = FakeRoutinesRepository()
      ..detail = sampleRoutine(id: 'r1', name: 'Leki');
    await _pump(t, FakeProgress(), const RoutineDetailScreen(routineId: 'r1'), [
      routinesRepositoryProvider.overrideWithValue(repo),
      routinesClockProvider.overrideWithValue(() => DateTime(2026, 12, 26, 10)),
      filesRepositoryProvider.overrideWithValue(files),
    ]);
    await t.tap(find.byKey(const Key('files-row-a.md')));
    await t.pumpAndSettle();
    expect(find.text('Pierwsza'), findsOneWidget);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(find.text('Druga'), findsOneWidget);
    expect(find.text('Pierwsza'), findsNothing);
    await t.tap(find.byKey(const Key('matter-preview-close')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('matter-preview')), findsNothing);
  });
}
