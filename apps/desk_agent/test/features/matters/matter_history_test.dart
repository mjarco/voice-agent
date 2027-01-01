import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/conversation_summary.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/chat/domain/conversation_summaries.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/features/matters/matter_words.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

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

final _today = DateTime(2026, 12, 23, 10);

/// PA's summary route: each ask waits until the test answers it.
class _FakeSummaries implements ConversationSummaries {
  final asks = <(String, String?, String?)>[];
  final _pending = <Completer<ConversationSummary>>[];

  @override
  Future<ConversationSummary> summary(
    String conversationId, {
    String? fromEventId,
    String? toEventId,
    bool write = true,
  }) {
    asks.add((conversationId, fromEventId, toEventId));
    final c = Completer<ConversationSummary>();
    _pending.add(c);
    return c.future;
  }

  void answer(String text) => _pending
      .removeAt(0)
      .complete(ConversationSummary(conversationId: asks.last.$1, text: text));

  void fail(SummaryFailure failure, [String message = 'x']) => _pending
      .removeAt(0)
      .completeError(ConversationSummaryException(failure, message));
}

/// PA's list of conversations, where a thread's session is found.
class _Conversations implements ChatRepository {
  _Conversations(this.list);
  final List<Conversation> list;
  int lists = 0;

  @override
  Future<List<Conversation>> listConversations() async {
    lists++;
    return list;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}

final _c1 = Conversation(
  conversationId: 'c1',
  sessionId: 's1',
  status: ConversationStatus.open,
  createdAt: DateTime(2026, 12, 21),
  eventCount: 12,
  firstMessagePreview: 'Co kupić na święta',
  subject: 'matter',
  matterId: 'm1',
  matterTitle: 'Prezenty',
);

/// A matter with one conversation of its own and one of a mini matter.
FakeMattersRepository _repo({LinkSummary? summary}) {
  final m = MatterSummary.fromMap({
    'id': 'm1',
    'title': 'Prezenty',
    'status': 'active',
  });
  return FakeMattersRepository(
    matters: [m],
    details: {
      'm1': MatterDetail(
        matter: m,
        links: [
          MatterLink(
            id: 'l1',
            kind: MatterLinkKind.conversation,
            targetId: 'c1',
            fromEventId: 'e1',
            toEventId: 'e6',
            label: 'Co kupić na święta',
            turns: 6,
            lastAt: _today.subtract(const Duration(days: 2)),
            summary: summary,
          ),
        ],
        miniConversations: [
          MatterLink(
            id: 'l9',
            kind: MatterLinkKind.conversation,
            targetId: 'c9',
            label: 'Szal czy rękawiczki',
            turns: 4,
            lastAt: _today.subtract(const Duration(days: 1)),
            matterId: 'm2',
            matterTitle: 'Prezent dla mamy',
          ),
        ],
      ),
    },
  );
}

Future<Widget> _host(
  FakeMattersRepository repo, [
  _FakeSummaries? summaries,
  List<Override> more = const [],
]) async {
  SharedPreferences.setMockInitialValues({
    'pa_api_base_url': 'http://host:8898/api/v1',
  });
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      mattersRepositoryProvider.overrideWithValue(repo),
      mattersClockProvider.overrideWithValue(() => _today),
      matterTasksProvider.overrideWith((ref, id) async => const []),
      conversationSummariesProvider.overrideWithValue(
        summaries ?? _FakeSummaries(),
      ),
      ...more,
    ],
    child: const MaterialApp(
      home: DeskKeys(child: MatterPage(matterId: 'm1')),
    ),
  );
}

Future<void> _wide(WidgetTester t) async {
  t.view.physicalSize = const Size(1400, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('a mini matter\'s conversation shows in the history with its '
      'matter, and is not unlinked here', (t) async {
    await _wide(t);
    await t.pumpWidget(await _host(_repo()));
    await t.pumpAndSettle();

    final own = find.byKey(const Key('matter-story-conversation-l1'));
    final mini = find.byKey(const Key('matter-story-mini-conversation-l9'));
    expect(own, findsOneWidget);
    expect(mini, findsOneWidget);
    expect(find.text('Rozmowa: Co kupić na święta (6)'), findsOneWidget);
    expect(
      find.text('Rozmowa w „Prezent dla mamy”: Szal czy rękawiczki (4)'),
      findsOneWidget,
    );
    // Newest first: the mini matter's talk of yesterday above.
    expect(t.getTopLeft(mini).dy, lessThan(t.getTopLeft(own).dy));
    expect(find.byKey(const Key('matter-link-remove-l1')), findsOneWidget);
    expect(find.byKey(const Key('matter-link-remove-l9')), findsNothing);
  });

  group('a conversation opens into its summary', () {
    Future<_FakeSummaries> open(WidgetTester t, {LinkSummary? summary}) async {
      await _wide(t);
      final summaries = _FakeSummaries();
      await t.pumpWidget(await _host(_repo(summary: summary), summaries));
      await t.pumpAndSettle();
      return summaries;
    }

    testWidgets('a current summary on the link is shown, PA is not asked; '
        'a second click closes it', (t) async {
      final summaries = await open(
        t,
        summary: const LinkSummary(text: 'Wybrano książkę.', current: true),
      );
      expect(find.byKey(const Key('matter-summary-l1')), findsNothing);
      await t.tap(find.text('Rozmowa: Co kupić na święta (6)'));
      await t.pumpAndSettle();
      expect(find.text('Wybrano książkę.'), findsOneWidget);
      expect(summaries.asks, isEmpty);
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pumpAndSettle();
      expect(find.text('Wybrano książkę.'), findsNothing);
    });

    testWidgets('with none kept, PA writes it for the joined part while the '
        'row says so', (t) async {
      final summaries = await open(t);
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pump();
      expect(summaries.asks, [('c1', 'e1', 'e6')]);
      expect(find.text('Piszę podsumowanie…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      summaries.answer('Ustalono listę prezentów.');
      await t.pumpAndSettle();
      expect(find.text('Piszę podsumowanie…'), findsNothing);
      expect(find.text('Ustalono listę prezentów.'), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget);
    });

    testWidgets('a stale one is shown while PA writes a fresh one', (t) async {
      final summaries = await open(
        t,
        summary: const LinkSummary(text: 'Stare.', current: false),
      );
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pump();
      expect(find.text('Stare.'), findsOneWidget);
      expect(
        find.text('Rozmowa toczyła się dalej, piszę nowe podsumowanie…'),
        findsOneWidget,
      );
      summaries.answer('Nowe.');
      await t.pumpAndSettle();
      expect(find.text('Stare.'), findsNothing);
      expect(find.text('Nowe.'), findsOneWidget);
    });

    testWidgets('a PA without summaries, or with them off, says so; no retry', (
      t,
    ) async {
      final summaries = await open(t);
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pump();
      summaries.fail(SummaryFailure.unsupported);
      await t.pumpAndSettle();
      expect(
        find.text('Ta wersja personal-agent nie pisze podsumowań rozmów.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('matter-summary-retry-l1')), findsNothing);
      expect(t.takeException(), isNull);

      // The mini matter's conversation opens the same way.
      await t.tap(find.byKey(const Key('matter-story-expand-l9')));
      await t.pump();
      expect(summaries.asks.last, ('c9', null, null));
      summaries.fail(SummaryFailure.unavailable);
      await t.pumpAndSettle();
      expect(
        find.text('Podsumowania rozmów są wyłączone w personal-agent.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('matter-summary-retry-l9')), findsNothing);
    });

    testWidgets('a failed write says why and is asked again with Ponów', (
      t,
    ) async {
      final summaries = await open(t);
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pump();
      summaries.fail(SummaryFailure.failed, 'Model nie odpowiedział');
      await t.pumpAndSettle();
      expect(
        find.text('Nie udało się napisać podsumowania: Model nie odpowiedział'),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('matter-summary-retry-l1')));
      await t.pump();
      expect(summaries.asks, hasLength(2));
      summaries.answer('Teraz się udało.');
      await t.pumpAndSettle();
      expect(find.text('Teraz się udało.'), findsOneWidget);
    });

    testWidgets('a conversation that is gone says so', (t) async {
      final summaries = await open(t);
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pump();
      summaries.fail(SummaryFailure.notFound);
      await t.pumpAndSettle();
      expect(
        find.text(
          'Nie ma czego podsumować: tej rozmowy albo jej części już nie ma.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Przejdź do wątku', () {
    Future<(ProviderContainer, FakeMattersRepository, _Conversations)> open(
      WidgetTester t,
      List<Conversation> list,
    ) async {
      await _wide(t);
      final repo = _repo(
        summary: const LinkSummary(text: 'Wybrano książkę.', current: true),
      );
      final chats = _Conversations(list);
      await t.pumpWidget(
        await _host(repo, null, [
          chatRepositoryProvider.overrideWithValue(chats),
        ]),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(
        t.element(find.byType(MatterPage)),
      );
      return (container, repo, chats);
    }

    testWidgets('asks for the whole thread, with its session, beside the '
        'rail; Back reads the matter again', (t) async {
      final (container, repo, chats) = await open(t, [_c1]);
      // Read when the request is made, before the shell would take it.
      PageRequest? asked;
      container.listen<PageRequest?>(
        pageRequestProvider,
        (_, next) => asked ??= next,
      );
      await t.tap(find.byKey(const Key('matter-story-open-l1')));
      await t.pumpAndSettle();
      expect(chats.lists, 1);
      expect(asked, isA<ConversationPageRequest>());
      final c = (asked! as ConversationPageRequest).conversation;
      expect(c.conversationId, 'c1');
      expect(c.sessionId, 's1');
      expect(c.onMatter, isTrue);

      final before = repo.fetches;
      asked!.onClosed!();
      await t.pumpAndSettle();
      expect(repo.fetches, before + 1);
    });

    testWidgets('a conversation PA no longer lists says so, opens nothing', (
      t,
    ) async {
      final (container, _, _) = await open(t, const []);
      await t.tap(find.byKey(const Key('matter-story-open-l1')));
      await t.pumpAndSettle();
      expect(container.read(pageRequestProvider), isNull);
      expect(
        find.text('Nie udało się otworzyć wątku: tej rozmowy już nie ma'),
        findsOneWidget,
      );
    });

    testWidgets('offered also when there is no summary', (t) async {
      await _wide(t);
      final summaries = _FakeSummaries();
      await t.pumpWidget(await _host(_repo(), summaries));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('matter-story-expand-l1')));
      await t.pump();
      // While PA writes, and after it failed.
      expect(find.byKey(const Key('matter-story-open-l1')), findsOneWidget);
      summaries.fail(SummaryFailure.unsupported);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('matter-story-open-l1')), findsOneWidget);
    });
  });

  testWidgets('↓ Enter opens a conversation of the history, Enter closes '
      'it; ⌘R reads the matter again (A24 keys)', (t) async {
    await _wide(t);
    final repo = _repo(
      summary: const LinkSummary(text: 'Wybrano książkę.', current: true),
    );
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    // The fold of the history, the mini matter's conversation (newest), ours.
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.enter);
    expect(find.text('Wybrano książkę.'), findsOneWidget);
    await press(t, LogicalKeyboardKey.enter);
    expect(find.text('Wybrano książkę.'), findsNothing);
    final before = repo.fetches;
    await press(t, LogicalKeyboardKey.keyR, meta: true);
    expect(repo.fetches, before + 1);
  });

  testWidgets('the summary is a semantics node of its own, under its row, '
      'not merged into the Historia title', (t) async {
    await _wide(t);
    final semantics = t.ensureSemantics();
    await t.pumpWidget(
      await _host(
        _repo(
          summary: const LinkSummary(text: 'Wybrano książkę.', current: true),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('matter-story-expand-l1')));
    await t.pumpAndSettle();
    final title = t.getSemantics(find.text('Historia'));
    expect(title.label, isNot(contains('Wybrano książkę.')));
    final summary = t.getSemantics(find.text('Wybrano książkę.'));
    expect(summary.label, contains('Wybrano książkę.'));
    expect(summary.label, isNot(contains('Historia')));
    semantics.dispose();
  });

  testWidgets('two parts of one conversation and two ticks with the same '
      'text each get a row of their own', (t) async {
    await _wide(t);
    final m = MatterSummary.fromMap({
      'id': 'm1',
      'title': 'Prezenty',
      'status': 'active',
    });
    final repo = FakeMattersRepository(
      matters: [m],
      details: {
        'm1': MatterDetail(
          matter: m,
          timeline: [
            const MatterEntry(
              id: 'f1',
              kind: MatterEntryKind.progress,
              text: 'plik a.md',
              source: 'file',
            ),
            for (final days in [1, 8])
              MatterEntry(
                kind: MatterEntryKind.tick,
                text: 'done: Podlać kwiaty',
                createdAt: _today.subtract(Duration(days: days)),
              ),
          ],
          links: [
            for (final (id, from, to) in [
              ('l1', 'e1', 'e4'),
              ('l2', 'e9', 'e12'),
            ])
              MatterLink(
                id: id,
                kind: MatterLinkKind.conversation,
                targetId: 'c1',
                fromEventId: from,
                toEventId: to,
                label: 'Co kupić na święta',
                turns: 4,
                lastAt: _today.subtract(const Duration(days: 2)),
              ),
          ],
        ),
      },
    );
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(
      find.byKey(const Key('matter-story-conversation-l1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('matter-story-conversation-l2')),
      findsOneWidget,
    );
    expect(find.text('Rozmowa: Co kupić na święta (4)'), findsNWidgets(2));
    // No notes: the conversations come first, the rest is a filter away.
    expect(find.textContaining('Podlać kwiaty'), findsNothing);
    await t.tap(find.byKey(const Key('matter-story-filter-all')));
    await t.pumpAndSettle();
    expect(find.textContaining('Podlać kwiaty'), findsNWidgets(2));
  });

  testWidgets('a mini matter\'s conversation without its matter\'s title '
      'still reads as a mini matter\'s, with no Odłącz', (t) async {
    await _wide(t);
    final m = MatterSummary.fromMap({
      'id': 'm1',
      'title': 'Prezenty',
      'status': 'active',
    });
    final repo = FakeMattersRepository(
      matters: [m],
      details: {
        'm1': MatterDetail(
          matter: m,
          miniConversations: [
            MatterLink.fromMap({
              'id': 'l9',
              'kind': 'conversation',
              'target_id': 'c9',
              'label': 'Szal czy rękawiczki',
              'turns': 4,
              'matter_id': 'm2',
              'matter_title': '',
            }),
          ],
        ),
      },
    );
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    expect(
      find.text('Rozmowa w mini sprawie: Szal czy rękawiczki (4)'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('matter-story-mini-conversation-l9')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('matter-link-remove-l9')), findsNothing);
  });

  // Z13: the look with signals.
  testWidgets('over the columns four tiles; late tasks under the current; the '
      'history over both, filtered by kind', (t) async {
    await _wide(t);
    final m = MatterSummary.fromMap({
      'id': 'm1',
      'title': 'Prezenty',
      'status': 'waiting',
      'waiting_for': 'paczka',
      'next_step': 'zadzwonić',
      'progress': {'done': 2, 'open': 3, 'overdue': 1, 'tone': 'orange'},
    });
    final repo = _repo();
    repo.details['m1'] = MatterDetail(
      matter: m,
      links: repo.details['m1']!.links,
    );
    MatterTask task(String id, {bool overdue = false}) => MatterTask(
      routine: Routine.fromMap({
        'id': id,
        'name': id,
        'kind': 'one_off',
        'status': 'active',
      }),
      when: overdue ? 'od 20.12' : 'jutro',
      overdue: overdue,
      canTick: true,
    );
    await t.pumpWidget(
      await _host(repo, null, [
        matterTasksProvider.overrideWith(
          (ref, id) async => [task('stare', overdue: true), task('nowe')],
        ),
      ]),
    );
    await t.pumpAndSettle();
    expect(find.text('paczka'), findsOneWidget);
    expect(find.text('zadzwonić'), findsOneWidget);
    expect(find.byKey(const Key('matter-tile-late')), findsOneWidget);
    expect(find.text('nie w tym tygodniu'), findsOneWidget);
    expect(find.text('2 z 5'), findsOneWidget);
    double top(String text) => t.getTopLeft(find.text(text)).dy;
    expect(top('nowe'), lessThan(top('stare')));

    final talk = find.byKey(const Key('matter-story-conversation-l1'));
    expect(talk, findsOneWidget);
    final field = find.byKey(const Key('progress-text'));
    expect(t.getTopLeft(field).dy, lessThan(top('nowe')));
    await t.tap(find.byKey(const Key('matter-story-filter-actions')));
    await t.pumpAndSettle();
    expect(talk, findsNothing);
  });
}
