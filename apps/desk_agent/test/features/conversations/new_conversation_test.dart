import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/conversations/conversation_chat_controller.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversation_draft.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/conversations/conversations_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

/// A chat repository whose stream the test feeds by hand.
class ScriptedChat implements ChatRepository {
  final sends =
      <({String session, String content, Map<String, dynamic>? subject})>[];
  final eventsRead = <String>[];
  StreamController<SseEvent>? stream;
  Map<String, List<ConversationEvent>> events = {};

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) {
    sends.add((session: sessionId, content: content, subject: subject));
    stream = StreamController<SseEvent>();
    return stream!.stream;
  }

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async {
    eventsRead.add(conversationId);
    return events[conversationId] ?? const [];
  }

  @override
  Future<List<Conversation>> listConversations() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

ConversationEvent _turn(String id, String role, String content) =>
    ConversationEvent.fromMap({
      'event_id': id,
      'conversation_id': 'c-new',
      'sequence': 1,
      'role': role,
      'content': content,
      'received_at': '2026-12-22T09:00:00Z',
    });

const _result =
    '{"conversation_id":"c-new","user_event_id":"u1","reply":"Dzień dobry"}';

void main() {
  test('a result names the conversation a new session started', () async {
    final repo = ScriptedChat();
    String? named;
    final c = ConversationChatController(repo, onAnswered: (id) => named = id);

    c.sendTo(
      sessionId: 'fresh',
      subject: UtteranceSubject.diet,
      text: 'co dziś?',
    );
    expect(repo.sends.single.session, 'fresh');
    expect(repo.sends.single.subject, {'kind': 'diet'});
    repo.stream!.add(const SseEvent(event: 'result', data: _result));
    await Future<void>.delayed(Duration.zero);

    expect(named, 'c-new');
    expect(c.conversationId, 'c-new');
    expect(c.currentState, isA<ChatIdle>());
    c.dispose();
  });

  Widget host(
    ChatRepository repo,
    Widget home, {
    List<MatterSummary> matters = const [],
  }) {
    return ProviderScope(
      overrides: [
        chatRepositoryProvider.overrideWithValue(repo),
        conversationMattersProvider.overrideWith((ref) async => matters),
      ],
      child: MaterialApp(home: home),
    );
  }

  testWidgets(
    'a draft invites a first message, then becomes the conversation',
    (t) async {
      final repo = ScriptedChat()
        ..events = {
          'c-new': [
            _turn('e1', 'user', 'Jak minął dzień?'),
            _turn('e2', 'agent', 'Spokojnie.'),
          ],
        };
      await t.pumpWidget(
        host(
          repo,
          const ConversationDetailScreen.draft(draft: ConversationDraft.day),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Nowa rozmowa'), findsOneWidget);
      expect(find.text('Ogólna'), findsOneWidget);
      expect(find.text('Napisz pierwszą wiadomość.'), findsOneWidget);
      expect(repo.eventsRead, isEmpty);

      await t.enterText(
        find.byKey(const Key('conversation-input')),
        'Jak minął dzień?',
      );
      await t.tap(find.byTooltip('Wyślij'));
      await t.pump();
      expect(repo.sends.single.content, 'Jak minął dzień?');
      // A day conversation sends no subject (ADR-NET-008).
      expect(repo.sends.single.subject, isNull);

      repo.stream!.add(const SseEvent(event: 'result', data: _result));
      await t.pumpAndSettle();

      expect(repo.eventsRead.toSet(), {'c-new'});
      expect(find.text('Spokojnie.'), findsOneWidget);
      // The first message is the title now.
      expect(find.text('Jak minął dzień?'), findsWidgets);

      // The field keeps the cursor after Enter (A15 D5).
      await t.enterText(find.byKey(const Key('conversation-input')), 'Enterem');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pump();
      final field = t.widget<TextField>(
        find.byKey(const Key('conversation-input')),
      );
      expect(field.focusNode!.hasFocus, isTrue);
      expect(repo.sends.last.content, 'Enterem');
      repo.stream!.add(const SseEvent(event: 'result', data: _result));
      await t.pumpAndSettle();

      // The next message goes on in the same session.
      await t.enterText(
        find.byKey(const Key('conversation-input')),
        'A jutro?',
      );
      await t.tap(find.byTooltip('Wyślij'));
      await t.pump();
      expect(repo.sends.last.session, repo.sends.first.session);
      repo.stream!.add(const SseEvent(event: 'result', data: _result));
      await t.pumpAndSettle();
    },
  );

  testWidgets('a chat box in a page talks in its subject, does not take the '
      'cursor, and tells the page after each answer (A28 D7)', (t) async {
    final repo = ScriptedChat()
      ..events = {
        'c-new': [
          _turn('e1', 'user', 'Dopisz mleko'),
          _turn('e2', 'agent', 'Dopisane.'),
        ],
      };
    var answered = 0;
    await t.pumpWidget(
      host(
        repo,
        Scaffold(
          body: SizedBox(
            height: 400,
            child: ConversationDetailScreen.panel(
              panel: ChatPanelSpec(
                subject: const UtteranceSubject.matter('m1'),
                matterTitle: 'Prezenty',
                title: 'Rozmowa o sprawie',
                hint: 'Napisz, co zrobić.',
                onAnswered: () => answered++,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Rozmowa o sprawie'), findsOneWidget);
    expect(find.text('Sprawa: Prezenty'), findsOneWidget);
    expect(find.text('Napisz, co zrobić.'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    final field = t.widget<TextField>(
      find.byKey(const Key('conversation-input')),
    );
    expect(field.focusNode!.hasFocus, isFalse);

    await t.enterText(
      find.byKey(const Key('conversation-input')),
      'Dopisz mleko',
    );
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    expect(repo.sends.single.subject, {'kind': 'matter', 'matter_id': 'm1'});
    expect(answered, 0);
    repo.stream!.add(const SseEvent(event: 'result', data: _result));
    await t.pumpAndSettle();
    expect(answered, 1);
    expect(find.text('Dopisane.'), findsOneWidget);
  });

  testWidgets('a box with a lead-in puts it before the first message only '
      '(A31)', (t) async {
    final repo = ScriptedChat()
      ..events = {
        'c-new': [_turn('e2', 'agent', 'Dopisane.')],
      };
    await t.pumpWidget(
      host(
        repo,
        Scaffold(
          body: SizedBox(
            height: 400,
            child: ConversationDetailScreen.panel(
              panel: const ChatPanelSpec(
                subject: UtteranceSubject.diet,
                title: 'Zmiany z agentem',
                leadIn: 'Przepis „Leczo”:',
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const Key('conversation-input')),
      'dopisz sposób',
    );
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    expect(repo.sends.single.content, 'Przepis „Leczo”: dopisz sposób');
    expect(repo.sends.single.subject, {'kind': 'diet'});
    repo.stream!.add(const SseEvent(event: 'result', data: _result));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('conversation-input')), 'i tagi');
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    expect(repo.sends.last.content, 'i tagi');
  });

  Future<Widget> rozmowy(
    ChatRepository repo,
    List<MatterSummary> matters,
  ) async {
    SharedPreferences.setMockInitialValues({
      'pa_api_base_url': 'http://pa.test/api/v1',
    });
    final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(),
      tokenStore: InMemoryTokenStore(),
    );
    return ProviderScope(
      overrides: [
        deskConfigServiceProvider.overrideWithValue(service),
        chatRepositoryProvider.overrideWithValue(repo),
        conversationMattersProvider.overrideWith((ref) async => matters),
      ],
      child: const MaterialApp(home: Scaffold(body: ConversationsScreen())),
    );
  }

  testWidgets('Nowa offers a general one, the diet and a matter', (t) async {
    await t.pumpWidget(await rozmowy(ScriptedChat(), const []));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('conversations-new')));
    await t.pumpAndSettle();
    expect(find.text('Ogólna'), findsOneWidget);
    expect(find.text('O jedzeniu'), findsOneWidget);
    expect(find.text('O sprawie…'), findsOneWidget);

    await t.tap(find.text('O jedzeniu'));
    await t.pumpAndSettle();
    expect(find.text('Nowa rozmowa'), findsOneWidget);
    expect(find.text('Jedzenie'), findsOneWidget);
  });

  testWidgets('a matter is picked, filtered by title, and heads the thread', (
    t,
  ) async {
    final repo = ScriptedChat();
    await t.pumpWidget(
      await rozmowy(repo, const [
        MatterSummary(
          id: 'm1',
          title: 'Przepisanie działki',
          status: MatterStatus.active,
        ),
        MatterSummary(
          id: 'm2',
          title: 'Wymiana okien',
          status: MatterStatus.waiting,
        ),
      ]),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('conversations-new')));
    await t.pumpAndSettle();
    await t.tap(find.text('O sprawie…'));
    await t.pumpAndSettle();

    expect(find.text('Przepisanie działki'), findsOneWidget);
    expect(find.text('Wymiana okien'), findsOneWidget);
    await t.enterText(find.byKey(const Key('matter-picker-filter')), 'okien');
    await t.pumpAndSettle();
    expect(find.text('Przepisanie działki'), findsNothing);

    await t.tap(find.byKey(const Key('matter-picker-m2')));
    await t.pumpAndSettle();
    expect(find.text('Sprawa: Wymiana okien'), findsOneWidget);

    await t.enterText(
      find.byKey(const Key('conversation-input')),
      'Co z oknami?',
    );
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    expect(repo.sends.single.subject, {'kind': 'matter', 'matter_id': 'm2'});
    repo.stream!.add(const SseEvent(event: 'result', data: _result));
    await t.pumpAndSettle();
  });

  test('a general conversation with no message yet is "Rozmowa ogólna" '
      '(A18 D4)', () {
    final c = Conversation.fromMap({
      'conversation_id': 'c-day',
      'session_id': 's-day',
      'status': 'open',
      'created_at': '2026-12-23T09:00:00Z',
      'event_count': 0,
      'subject': 'day',
    });
    expect(conversationTitle(c), 'Rozmowa ogólna');
    expect(conversationSubjectLine(c), 'Ogólna');
  });
}
