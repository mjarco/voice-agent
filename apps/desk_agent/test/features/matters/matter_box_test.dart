import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/triage_actions.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/main.dart';

import '../../app/keys.dart';

/// A34 D2: a matter's triage is held in the chat box of the matter's page,
/// and its past talks show in that box ("triaż sprawy powinien się odbywać
/// w chacie w widoku sprawy / tak samo historyczne chaty powinny się tam
/// właśnie wyświetlać").

class _Chat implements ChatRepository {
  final sent = <(String, Map<String, dynamic>?)>[];

  @override
  Future<List<Conversation>> listConversations() async => [
    Conversation(
      conversationId: 'c1',
      sessionId: 's1',
      status: ConversationStatus.open,
      createdAt: DateTime.utc(2026, 12, 22, 10),
      eventCount: 2,
      firstMessagePreview: 'Co kupić na święta',
      subject: 'matter',
      matterId: 'm1',
      matterTitle: 'Prezenty',
    ),
  ];

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async => [
    for (final (i, (role, content)) in [
      if (conversationId == 'c1') ...[
        ('user', 'Co kupić na święta?'),
        ('agent', 'Książka o ogrodach.'),
      ] else ...[
        ('user', triageStarter),
        ('agent', 'Dlaczego ta sprawa stoi?'),
      ],
    ].indexed)
      ConversationEvent.fromMap({
        'event_id': 'e$i',
        'conversation_id': conversationId,
        'sequence': i + 1,
        'role': role,
        'content': content,
        'received_at': '2026-12-22T10:00:0${i}Z',
      }),
  ];

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) {
    sent.add((content, subject));
    return Stream.value(
      const SseEvent(
        event: 'result',
        data:
            '{"conversation_id":"c2","user_event_id":"u1",'
            '"reply":"Dlaczego ta sprawa stoi?"}',
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}

Future<(ProviderContainer, _Chat)> _app(
  WidgetTester t, {
  int moreLinks = 0,
}) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final chat = _Chat();
  final matter = MatterSummary.fromMap({
    'id': 'm1',
    'title': 'Prezenty',
    'status': 'active',
  });
  final container = ProviderContainer(
    overrides: [
      chatRepositoryProvider.overrideWithValue(chat),
      matterDetailProvider.overrideWith(
        (ref, id) async => MatterDetail(
          matter: matter,
          links: [
            MatterLink(
              id: 'l1',
              kind: MatterLinkKind.conversation,
              targetId: 'c1',
              label: 'Co kupić na święta',
              turns: 2,
              lastAt: DateTime.utc(2026, 12, 22, 10),
              summary: const LinkSummary(
                text: 'Wybrano książkę.',
                current: true,
              ),
            ),
            for (var i = 0; i < moreLinks; i++)
              MatterLink(
                id: 'x$i',
                kind: MatterLinkKind.conversation,
                targetId: 'cx$i',
                label: 'Rozmowa $i',
                turns: 1,
                lastAt: DateTime.utc(2026, 12, 1, 10, i),
              ),
          ],
        ),
      ),
      matterTasksProvider.overrideWith((ref, id) async => const []),
    ],
  );
  addTearDown(container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ),
  );
  await t.pumpAndSettle();
  return (container, chat);
}

Finder _inBox(Finder f) =>
    find.descendant(of: find.byKey(const Key('chat-panel')), matching: f);

void main() {
  testWidgets('a triage\'s talk starts in the matter\'s chat box as the page '
      'opens', (t) async {
    final (container, chat) = await _app(t);
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const MatterPageRequest('m1', startTalk: triageStarter);
    await t.pumpAndSettle();

    expect(find.byType(MatterPage), findsOneWidget);
    expect(chat.sent.map((s) => s.$1), [triageStarter]);
    expect(chat.sent.single.$2, {'kind': 'matter', 'matter_id': 'm1'});
    expect(_inBox(find.text(triageStarter)), findsWidgets);
    expect(_inBox(find.textContaining('Dlaczego ta sprawa stoi?')), findsOne);
  });

  testWidgets('a matter\'s page opened plainly starts no talk', (t) async {
    final (container, chat) = await _app(t);
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const MatterPageRequest('m1');
    await t.pumpAndSettle();
    expect(find.byType(MatterPage), findsOneWidget);
    expect(chat.sent, isEmpty);
  });

  testWidgets('a past talk of the history goes on in the box; "Nowa rozmowa" '
      'gives a fresh one', (t) async {
    final (container, chat) = await _app(t);
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const MatterPageRequest('m1');
    await t.pumpAndSettle();
    expect(_inBox(find.text('Książka o ogrodach.')), findsNothing);

    await t.tap(find.byKey(const Key('matter-story-expand-l1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('matter-story-here-l1')));
    await t.pumpAndSettle();
    expect(_inBox(find.text('Książka o ogrodach.')), findsOneWidget);
    expect(
      find.byType(MatterPage).hitTestable(),
      findsOneWidget,
      reason: 'the page stays; no thread is pushed over it',
    );

    await t.tap(find.byKey(const Key('chat-panel-new')));
    await t.pumpAndSettle();
    expect(_inBox(find.text('Książka o ogrodach.')), findsNothing);
    expect(find.byKey(const Key('chat-panel-new')), findsNothing);
    expect(chat.sent, isEmpty);
  });

  testWidgets('the triage\'s line goes once, also when the box is scrolled '
      'away and back (review of D2)', (t) async {
    final (container, chat) = await _app(t, moreLinks: 60);
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const MatterPageRequest('m1', startTalk: triageStarter);
    await t.pumpAndSettle();
    expect(chat.sent, hasLength(1));
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    // In a narrow window the box and the blocks share one list.
    t.view.physicalSize = const Size(900, 300);
    await t.pumpAndSettle();
    expect(chat.sent, hasLength(1));
    final column = t.state<ScrollableState>(
      find
          .ancestor(
            of: find.byKey(const Key('chat-panel')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // The box stands last there.
    column.position.jumpTo(column.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(
      column.position.pixels,
      greaterThan(1000),
      reason: 'far from the top, where a lazy list lets go of the box',
    );
    column.position.jumpTo(0);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('chat-panel')).hitTestable(), findsNothing);
    column.position.jumpTo(column.position.maxScrollExtent);
    await t.pumpAndSettle();
    expect(chat.sent, hasLength(1));
    expect(_inBox(find.textContaining('Dlaczego ta sprawa stoi?')), findsOne);
  });

  testWidgets('with a talk in the box the arrows still walk the matter\'s '
      'rows, not the bubbles', (t) async {
    final (container, chat) = await _app(t);
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const MatterPageRequest('m1', startTalk: triageStarter);
    await t.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    await press(t, LogicalKeyboardKey.arrowDown);
    final list = activeTabContainer(container).read(shortcutTargetsProvider).list;
    expect(list?.cursorId, isNotNull);
    expect(
      t
          .element(find.byKey(const Key('chat-panel')))
          .findAncestorWidgetOfExactType<MatterPage>(),
      isNotNull,
    );
    expect(list?.cursorId, isNot(anyOf('e0', 'e1')));
  });

  testWidgets('what is typed in the box stays as the window narrows and '
      'widens again', (t) async {
    final (container, _) = await _app(t, moreLinks: 40);
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const MatterPageRequest('m1');
    await t.pumpAndSettle();
    final field = find.descendant(
      of: find.byKey(const Key('chat-panel')),
      matching: find.byType(TextField),
    );
    await t.enterText(field, 'nie wysłane');
    for (final width in [900.0, 1400.0]) {
      t.view.physicalSize = Size(width, 500);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).controller!.text, 'nie wysłane');
    }
  });

  testWidgets('what is typed in the box is there after leaving the matter', (
    t,
  ) async {
    final (container, _) = await _app(t);
    void open() =>
        activeTabContainer(container).read(pageRequestProvider.notifier).state =
            const MatterPageRequest('m1');
    final field = find.descendant(
      of: find.byKey(const Key('chat-panel')),
      matching: find.byType(TextField),
    );
    open();
    await t.pumpAndSettle();
    await t.enterText(field, 'nie wysłane');
    t.state<NavigatorState>(find.byType(Navigator).last).pop();
    await t.pumpAndSettle();
    expect(field, findsNothing);
    open();
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field).controller!.text, 'nie wysłane');
  });
}
