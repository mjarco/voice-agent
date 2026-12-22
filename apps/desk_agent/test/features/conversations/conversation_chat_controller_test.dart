import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/features/conversations/conversation_chat_controller.dart';

class FakeChatRepository implements ChatRepository {
  FakeChatRepository(this._events);
  final List<SseEvent> _events;
  int streamCalls = 0;
  String? lastSessionId;
  String? lastContent;
  Map<String, dynamic>? lastSubject;

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) {
    streamCalls++;
    lastSessionId = sessionId;
    lastContent = content;
    lastSubject = subject;
    return Stream.fromIterable(_events);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}

Conversation _conv({String subject = 'day', String? matterId}) =>
    Conversation.fromMap({
      'conversation_id': 'c1',
      'session_id': 'sess-1',
      'status': 'open',
      'created_at': '2026-12-22T09:00:00Z',
      'event_count': 2,
      'subject': subject,
      if (matterId != null) 'matter': {'id': matterId, 'title': 't'},
      'channel': 'typed',
    });

void main() {
  test('a result ends the send, idle again, and asks for a refetch', () async {
    var answered = 0;
    final repo = FakeChatRepository([const SseEvent(event: 'result', data: '{}')]);
    final c = ConversationChatController(repo, onAnswered: (_) => answered++);

    c.send(_conv(), 'cześć');
    await Future<void>.delayed(Duration.zero);

    expect(repo.streamCalls, 1);
    expect(repo.lastSessionId, 'sess-1');
    expect(repo.lastContent, 'cześć');
    expect(answered, 1);
    expect(c.currentState, isA<ChatIdle>());
    c.dispose();
  });

  test('an error surfaces its message and keeps the text', () async {
    final repo = FakeChatRepository(
        [const SseEvent(event: 'error', data: '{"error":"boom"}')]);
    final c = ConversationChatController(repo, onAnswered: (_) {});

    c.send(_conv(), 'cześć');
    await Future<void>.delayed(Duration.zero);

    final s = c.currentState;
    expect(s, isA<ChatSendError>());
    expect((s as ChatSendError).message, 'boom');
    expect(s.pending, 'cześć');
    c.dispose();
  });

  test('empty text does nothing', () async {
    final repo = FakeChatRepository([const SseEvent(event: 'result', data: '{}')]);
    final c = ConversationChatController(repo, onAnswered: (_) {});

    c.send(_conv(), '   ');
    await Future<void>.delayed(Duration.zero);

    expect(repo.streamCalls, 0);
    expect(c.currentState, isA<ChatIdle>());
    c.dispose();
  });

  test('a matter conversation sends the matter subject', () async {
    final repo = FakeChatRepository([const SseEvent(event: 'result', data: '{}')]);
    final c = ConversationChatController(repo, onAnswered: (_) {});

    c.send(_conv(subject: 'matter', matterId: 'm9'), 'co nowego?');
    await Future<void>.delayed(Duration.zero);

    expect(repo.lastSubject, {'kind': 'matter', 'matter_id': 'm9'});
    c.dispose();
  });
}
