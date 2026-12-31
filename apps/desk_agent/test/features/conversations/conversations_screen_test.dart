import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/conversations/conversations_screen.dart';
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

class FakeChatRepository implements ChatRepository {
  FakeChatRepository({this.items, this.error});
  final List<Conversation>? items;
  final Object? error;

  @override
  Future<List<Conversation>> listConversations() async {
    if (error != null) throw error!;
    return items!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this slice');
}

final _sample = [
  Conversation.fromMap({
    'conversation_id': 'c1',
    'session_id': 's1',
    'status': 'open',
    'created_at': '2026-12-22T09:00:00Z',
    'event_count': 4,
    'last_event_at': '2026-12-22T09:05:00Z',
    'first_message_preview': 'Kup mleko i chleb',
    'channel': 'voice',
  }),
  Conversation.fromMap({
    'conversation_id': 'c2',
    'session_id': 's2',
    'status': 'closed',
    'created_at': '2026-12-20T18:00:00Z',
    'event_count': 2,
    'subject': 'matter',
    'matter': {'id': 'm1', 'title': 'Przepisanie działki'},
    'channel': 'typed',
  }),
];

Future<Widget> _host({
  required String? apiBaseUrl,
  required ChatRepository repo,
}) async {
  SharedPreferences.setMockInitialValues(
      apiBaseUrl == null ? {} : {'pa_api_base_url': apiBaseUrl});
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      chatRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(
      home: DeskKeys(child: Scaffold(body: ConversationsScreen())),
    ),
  );
}

void main() {
  testWidgets('⌘N opens a new general conversation, the cursor in its field '
      '(A24 D3)', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeChatRepository(items: _sample),
    ));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.keyN, meta: true);
    expect(find.text('Nowa rozmowa'), findsOneWidget);
    expect(find.text('Ogólna'), findsOneWidget);
    final field =
        t.widget<TextField>(find.byKey(const Key('conversation-input')));
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('unconfigured shows the connect prompt, not the list', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakeChatRepository(items: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Kup mleko i chleb'), findsNothing);
  });

  testWidgets('configured renders conversations with meta', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeChatRepository(items: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Kup mleko i chleb'), findsOneWidget);
    expect(find.textContaining('4 wiadomości'), findsOneWidget);
    // Closed, on a matter: the matter title and "zamknięta" show in the meta.
    expect(find.textContaining('Przepisanie działki'), findsOneWidget);
    expect(find.textContaining('zamknięta'), findsOneWidget);
  });

  testWidgets('empty shows the no-conversations state', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeChatRepository(items: const []),
    ));
    await t.pumpAndSettle();
    expect(find.text('Brak rozmów.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeChatRepository(error: Exception('Brak sieci')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });

  testWidgets('beside the list: a click shows the talk, its unsent text stays '
      'over another talk and a narrow window; Enter opens its page', (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: _Talks(items: _sample),
    ));
    await t.pumpAndSettle();
    final field = find.byKey(const Key('conversation-input'));
    String typed() => t.widget<TextField>(field).controller!.text;
    expect(find.text('Wybierz rozmowę z listy.'), findsOneWidget);

    await t.tap(find.text('Przepisanie działki'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('talk-beside')), findsOneWidget);
    expect(find.byKey(const Key('talk-open-matter')), findsOneWidget);
    await t.enterText(field, 'nie wysłane');

    await t.tap(find.text('Kup mleko i chleb'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('talk-open-matter')), findsNothing);
    expect(typed(), isEmpty);
    await t.tap(find.text('Przepisanie działki'));
    await t.pumpAndSettle();
    expect(typed(), 'nie wysłane');

    t.view.physicalSize = const Size(800, 800);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('talk-beside')), findsNothing);
    await press(t, LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('conversation-subject')), findsOneWidget);
    expect(typed(), 'nie wysłane');
  });

  testWidgets('an answer goes on while another talk is shown', (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = _Talks(items: _sample);
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: repo,
    ));
    await t.pumpAndSettle();
    final field = find.byKey(const Key('conversation-input'));
    await t.tap(find.text('Przepisanie działki'));
    await t.pumpAndSettle();
    await t.enterText(field, 'pytanie');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pump();
    await t.tap(find.text('Kup mleko i chleb'));
    await t.pumpAndSettle();
    expect(repo.answer.hasListener, isTrue);
    // It fails meanwhile: the words are back in that talk's field.
    repo.answer.add(const SseEvent(event: 'error', data: '{"error":"Padło"}'));
    await t.pumpAndSettle();
    await t.tap(find.text('Przepisanie działki'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field).controller!.text, 'pytanie');
  });

  testWidgets('the filter leaves one kind of talks', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: _Talks(items: _sample),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Sprawy'));
    await t.pumpAndSettle();
    expect(find.text('Przepisanie działki'), findsOneWidget);
    expect(find.text('Kup mleko i chleb'), findsNothing);
    await t.tap(find.text('Jedzenie'));
    await t.pumpAndSettle();
    expect(find.text('Brak takich rozmów.'), findsOneWidget);
  });
}

/// Talks with no turns, and one answer that the test writes.
class _Talks extends FakeChatRepository {
  _Talks({super.items});

  final answer = StreamController<SseEvent>();

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async =>
      const [];

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) => answer.stream;
}
