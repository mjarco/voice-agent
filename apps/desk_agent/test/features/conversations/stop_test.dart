import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/features/conversations/conversation_chat_controller.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/menu_bar/quick_ask_controller.dart';

/// A chat repository whose answer never comes unless the test sends it, and
/// which records the cancels.
class HangingChat implements ChatRepository {
  final keys = <String>[];
  final sessions = <String>[];
  final contents = <String>[];
  final cancels = <({String session, String key})>[];
  StreamController<SseEvent>? stream;
  int eventReads = 0;

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) {
    sessions.add(sessionId);
    keys.add(idempotencyKey);
    contents.add(content);
    stream = StreamController<SseEvent>();
    return stream!.stream;
  }

  @override
  Future<void> cancelChat({
    required String sessionId,
    required String idempotencyKey,
  }) async {
    cancels.add((session: sessionId, key: idempotencyKey));
  }

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async {
    eventReads++;
    return const [];
  }

  @override
  Future<List<Conversation>> listConversations() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

final _conversation = Conversation.fromMap({
  'conversation_id': 'c1',
  'session_id': 's1',
  'status': 'open',
  'created_at': '2026-12-22T09:00:00Z',
  'event_count': 0,
  'first_message_preview': 'Wiersz o morzu',
});

const _late =
    '{"conversation_id":"c1","user_event_id":"u1","reply":"Długi wiersz."}';

void main() {
  test(
    'stop frees the thread at once; the rollback waits for the run to end',
    () async {
      final repo = HangingChat();
      var answered = 0;
      var stopped = 0;
      final c = ConversationChatController(repo, onAnswered: (_) => answered++);

      c.sendTo(
        sessionId: 's1',
        subject: UtteranceSubject.day,
        text: 'długi wiersz',
      );
      expect(c.currentState, isA<ChatSending>());
      c.stop(onStopped: () => stopped++);

      final s = c.currentState;
      expect(s, isA<ChatStopped>());
      expect((s as ChatStopped).pending, 'długi wiersz');
      // PA's run still goes on: nothing is rolled back yet.
      expect(repo.cancels, isEmpty);

      // The reply lands late: it is not taken, and now both are rolled back.
      repo.stream!.add(const SseEvent(event: 'result', data: _late));
      await Future<void>.delayed(Duration.zero);
      expect(answered, 0);
      expect(repo.cancels.single.session, 's1');
      expect(repo.cancels.single.key, repo.keys.single);
      expect(stopped, 1);

      // The stream closing after the result does not roll back twice.
      await repo.stream!.close();
      await Future<void>.delayed(Duration.zero);
      expect(repo.cancels, hasLength(1));

      // Nothing in flight: stop does nothing.
      c.stop();
      expect(repo.cancels, hasLength(1));
      c.dispose();
    },
  );

  test(
    'a stopped turn that ends in an error or a closed stream is rolled back',
    () async {
      final repo = HangingChat();
      final c = ConversationChatController(repo, onAnswered: (_) {});
      c.sendTo(sessionId: 's1', subject: UtteranceSubject.day, text: 'raz');
      c.stop();
      await repo.stream!.close();
      await Future<void>.delayed(Duration.zero);
      expect(repo.cancels, hasLength(1));
      c.dispose();
    },
  );

  test(
    'a send after a stop is not touched by the stopped turn\'s late reply',
    () async {
      final repo = HangingChat();
      var answered = 0;
      final c = ConversationChatController(repo, onAnswered: (_) => answered++);
      c.sendTo(sessionId: 's1', subject: UtteranceSubject.day, text: 'raz');
      final first = repo.stream!;
      c.stop();
      c.sendTo(sessionId: 's1', subject: UtteranceSubject.day, text: 'dwa');
      expect(repo.keys, hasLength(2));
      expect(repo.keys[0], isNot(repo.keys[1]));

      first.add(const SseEvent(event: 'result', data: _late));
      await Future<void>.delayed(Duration.zero);
      expect(answered, 0);
      expect(c.currentState, isA<ChatSending>());
      expect(repo.cancels.single.key, repo.keys[0]);
      c.dispose();
    },
  );

  test('leaving the thread after a stop still rolls the turn back', () async {
    final repo = HangingChat();
    final c = ConversationChatController(repo, onAnswered: (_) {});
    c.sendTo(sessionId: 's1', subject: UtteranceSubject.day, text: 'raz');
    c.stop();
    c.dispose();
    repo.stream!.add(const SseEvent(event: 'result', data: _late));
    await Future<void>.delayed(Duration.zero);
    expect(repo.cancels, hasLength(1));
  });

  testWidgets('a stopped first message of a box comes back without the '
      "page's lead-in, and goes again with it once (A31)", (t) async {
    final repo = HangingChat();
    await t.pumpWidget(
      ProviderScope(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(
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
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('conversation-input')), 'dopisz');
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    await t.tap(find.byKey(const Key('conversation-stop')));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(
      find.byKey(const Key('conversation-input')),
    );
    expect(field.controller!.text, 'dopisz');
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    expect(repo.contents, [
      'Przepis „Leczo”: dopisz',
      'Przepis „Leczo”: dopisz',
    ]);
  });

  testWidgets('the send button turns into stop; stop puts the text back', (
    t,
  ) async {
    final repo = HangingChat();
    await t.pumpWidget(
      ProviderScope(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: ConversationDetailScreen(conversation: _conversation),
        ),
      ),
    );
    await t.pumpAndSettle();

    await t.enterText(
      find.byKey(const Key('conversation-input')),
      'Napisz długi wiersz',
    );
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    expect(find.byKey(const Key('conversation-stop')), findsOneWidget);
    expect(find.byTooltip('Wyślij'), findsNothing);

    await t.tap(find.byKey(const Key('conversation-stop')));
    await t.pumpAndSettle();

    expect(find.text('Zatrzymane. Wiadomość wróciła do pola.'), findsOneWidget);
    final field = t.widget<TextField>(
      find.byKey(const Key('conversation-input')),
    );
    expect(field.controller!.text, 'Napisz długi wiersz');
    expect(find.byTooltip('Wyślij'), findsOneWidget);

    // PA's run ends: the turn is rolled back and the turns read again.
    final readsBefore = repo.eventReads;
    repo.stream!.add(const SseEvent(event: 'result', data: _late));
    await t.pumpAndSettle();
    expect(repo.cancels.single.session, 's1');
    expect(repo.eventReads, greaterThan(readsBefore));
    expect(find.text('Długi wiersz.'), findsNothing);
  });

  testWidgets('Esc stops the answer too', (t) async {
    final repo = HangingChat();
    await t.pumpWidget(
      ProviderScope(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        // The window's shortcuts carry Esc to the thread (A24 D1).
        child: MaterialApp(
          home: DeskKeys(
            child: ConversationDetailScreen(conversation: _conversation),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('conversation-input')), 'Wiersz');
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byTooltip('Wyślij'), findsOneWidget);
    repo.stream!.add(const SseEvent(event: 'result', data: _late));
    await t.pumpAndSettle();
    expect(repo.cancels, hasLength(1));
  });

  test('the popover\'s quick ask stops too, the question kept', () async {
    final repo = HangingChat();
    final c = QuickAskController(repo);
    c.ask('Co mam dziś?');
    c.stop();
    final s = c.currentState;
    expect(s, isA<QuickAskError>());
    expect((s as QuickAskError).pending, 'Co mam dziś?');
    expect(repo.cancels, isEmpty);

    // The late reply is not shown; the ask is rolled back, even after the
    // popover closed.
    c.dispose();
    repo.stream!.add(const SseEvent(event: 'result', data: _late));
    await Future<void>.delayed(Duration.zero);
    expect(repo.cancels.single.session, repo.sessions.single);
    expect(repo.cancels.single.key, repo.keys.single);
  });
}
