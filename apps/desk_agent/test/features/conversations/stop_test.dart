import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/features/conversations/conversation_chat_controller.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/menu_bar/quick_ask_controller.dart';

/// A chat repository whose answer never comes unless the test sends it, and
/// which records the cancels.
class HangingChat implements ChatRepository {
  final keys = <String>[];
  final sessions = <String>[];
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

void main() {
  test('stop lets the stream go and asks PA to roll the turn back', () async {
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
    await c.stop(onStopped: () => stopped++);

    expect(repo.cancels.single.session, 's1');
    expect(repo.cancels.single.key, repo.keys.single);
    final s = c.currentState;
    expect(s, isA<ChatStopped>());
    expect((s as ChatStopped).pending, 'długi wiersz');
    expect(stopped, 1);

    // A result that comes late is not taken.
    repo.stream!.add(const SseEvent(event: 'result', data: '{}'));
    await Future<void>.delayed(Duration.zero);
    expect(answered, 0);

    // Nothing in flight: stop does nothing.
    await c.stop();
    expect(repo.cancels, hasLength(1));
    c.dispose();
  });

  test('a stopped send can be sent again', () async {
    final repo = HangingChat();
    final c = ConversationChatController(repo, onAnswered: (_) {});
    c.sendTo(sessionId: 's1', subject: UtteranceSubject.day, text: 'raz');
    await c.stop();
    c.sendTo(sessionId: 's1', subject: UtteranceSubject.day, text: 'raz');
    expect(repo.keys, hasLength(2));
    expect(repo.keys[0], isNot(repo.keys[1]));
    c.dispose();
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
    final readsBefore = repo.eventReads;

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

    expect(repo.cancels.single.session, 's1');
    expect(find.text('Zatrzymane. Wiadomość wróciła do pola.'), findsOneWidget);
    final field = t.widget<TextField>(
      find.byKey(const Key('conversation-input')),
    );
    expect(field.controller!.text, 'Napisz długi wiersz');
    expect(find.byTooltip('Wyślij'), findsOneWidget);
    // The turns are read again, as PA rolled the turn back.
    expect(repo.eventReads, greaterThan(readsBefore));
  });

  testWidgets('Esc stops the answer too', (t) async {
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
    await t.enterText(find.byKey(const Key('conversation-input')), 'Wiersz');
    await t.tap(find.byTooltip('Wyślij'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(repo.cancels, hasLength(1));
  });

  test('the popover\'s quick ask stops too, the question kept', () async {
    final repo = HangingChat();
    final c = QuickAskController(repo);
    c.ask('Co mam dziś?');
    await c.stop();
    expect(repo.cancels.single.session, repo.sessions.single);
    expect(repo.cancels.single.key, repo.keys.single);
    final s = c.currentState;
    expect(s, isA<QuickAskError>());
    expect((s as QuickAskError).pending, 'Co mam dziś?');
    c.dispose();
  });
}
