import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/core/menu_bar/menu_bar_presence.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/conversations/conversations_screen.dart';
import 'package:desk_agent/features/menu_bar/menu_bar_popover.dart';
import 'package:desk_agent/features/menu_bar/quick_ask_controller.dart';
import 'package:desk_agent/features/today/today_providers.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class AnsweringChat implements ChatRepository {
  String? session;
  final eventsRead = <String>[];

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) {
    session = sessionId;
    return Stream.value(
      const SseEvent(
        event: 'result',
        data:
            '{"conversation_id":"conv-9","user_event_id":"u1","reply":"Masz dziś dwa spotkania."}',
      ),
    );
  }

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async {
    eventsRead.add(conversationId);
    return [
      ConversationEvent.fromMap({
        'event_id': 'e1',
        'conversation_id': conversationId,
        'sequence': 1,
        'role': 'user',
        'content': 'Co mam dziś?',
        'received_at': '2026-12-22T09:00:00Z',
      }),
      ConversationEvent.fromMap({
        'event_id': 'e2',
        'conversation_id': conversationId,
        'sequence': 2,
        'role': 'agent',
        'content': 'Masz dziś dwa spotkania.',
        'received_at': '2026-12-22T09:00:05Z',
      }),
    ];
  }

  @override
  Future<List<Conversation>> listConversations() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

class FakeTodayRepository implements TodayRepository {
  @override
  Future<TodayView> fetchToday() async => TodayView.fromMap({
    'day': '2026-12-22',
    'agenda': {'items': [], 'line': ''},
    'matters': {'items': []},
    'shopping': {'to_buy': 0, 'line': ''},
    'food': {'line': ''},
  });
  @override
  Future<void> run(TodayAction action) async {}
}

/// The tray presence, counting the full window's openings.
class FakePresence implements MenuBarPresence {
  int opened = 0;
  @override
  Future<void> openFull() async => opened++;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('an answer keeps its session and question to go on with', () async {
    final repo = AnsweringChat();
    final c = QuickAskController(repo);
    c.ask('Co mam dziś?');
    await Future<void>.delayed(Duration.zero);
    final s = c.currentState as QuickAnswered;
    expect(s.conversationId, 'conv-9');
    expect(s.sessionId, repo.session);
    expect(s.question, 'Co mam dziś?');
    c.dispose();
  });

  testWidgets('Rozmawiaj dalej asks Rozmowy for that conversation', (t) async {
    final presence = FakePresence();
    final container = ProviderContainer(
      overrides: [
        chatRepositoryProvider.overrideWithValue(AnsweringChat()),
        todayRepositoryProvider.overrideWithValue(FakeTodayRepository()),
        menuBarPresenceProvider.overrideWithValue(presence),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: MenuBarPopover()),
      ),
    );
    await t.pumpAndSettle();

    await t.enterText(find.byType(TextField), 'Co mam dziś?');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
    expect(find.text('Masz dziś dwa spotkania.'), findsOneWidget);

    // The answer copies whole (A18 D3).
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await t.tap(find.byKey(const Key('quick-copy')));
    await t.pump();
    expect(copied, ['Masz dziś dwa spotkania.']);
    await t.pump(const Duration(seconds: 2));

    await t.tap(find.byKey(const Key('quick-continue')));
    await t.pumpAndSettle();

    // In the tab shown (Z2 D11).
    final tab = activeTabContainer(container);
    final open = tab.read(openConversationProvider)!;
    expect(open.conversationId, 'conv-9');
    expect(open.firstMessagePreview, 'Co mam dziś?');
    expect(tab.read(selectedSectionProvider), DeskSection.rozmowy);
    expect(container.read(deskTabsProvider).tabs, hasLength(1));
    expect(presence.opened, 1);
  });

  testWidgets('with an unsaved edit in the tab shown, Rozmawiaj dalej opens '
      'a new tab', (t) async {
    final container = ProviderContainer(
      overrides: [
        chatRepositoryProvider.overrideWithValue(AnsweringChat()),
        todayRepositoryProvider.overrideWithValue(FakeTodayRepository()),
        menuBarPresenceProvider.overrideWithValue(FakePresence()),
      ],
    );
    addTearDown(container.dispose);
    final tabs = container.read(deskTabsProvider);
    final editing = tabs.active;
    editing.container.read(unsavedEditsProvider.notifier).state = {'page': 'notatki.md'};
    editing.container.read(selectedSectionProvider.notifier).state =
        DeskSection.pliki;
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: MenuBarPopover()),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Co mam dziś?');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('quick-continue')));
    await t.pumpAndSettle();

    expect(tabs.tabs, hasLength(2));
    expect(tabs.active, isNot(same(editing)));
    expect(editing.section, DeskSection.pliki);
    final tab = activeTabContainer(container);
    expect(tab.read(selectedSectionProvider), DeskSection.rozmowy);
    expect(tab.read(openConversationProvider)!.conversationId, 'conv-9');
  });

  testWidgets('Rozmowy opens the conversation it is asked for, once', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'pa_api_base_url': 'http://pa.test/api/v1',
    });
    final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(),
      tokenStore: InMemoryTokenStore(),
    );
    final repo = AnsweringChat();
    final container = ProviderContainer(
      overrides: [
        deskConfigServiceProvider.overrideWithValue(service),
        chatRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    container.read(openConversationProvider.notifier).state = Conversation(
      conversationId: 'conv-9',
      sessionId: 's-9',
      status: ConversationStatus.open,
      createdAt: DateTime(2026, 12, 22, 9),
      eventCount: 2,
      firstMessagePreview: 'Co mam dziś?',
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: ConversationsScreen())),
      ),
    );
    await t.pumpAndSettle();

    expect(find.text('Masz dziś dwa spotkania.'), findsOneWidget);
    expect(container.read(openConversationProvider), isNull);
    expect(repo.eventsRead, ['conv-9']);
    // One thread over Rozmowy, not two.
    expect(find.byType(BackButton), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Rozmowy'), findsOneWidget);
  });
}
