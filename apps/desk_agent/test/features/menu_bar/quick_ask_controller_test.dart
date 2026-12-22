import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/features/menu_bar/quick_ask_controller.dart';

class FakeChatRepository implements ChatRepository {
  FakeChatRepository(this._events);
  final List<SseEvent> _events;
  int streamCalls = 0;
  String? lastSessionId;
  String? lastContent;
  bool subjectWasDay = false;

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
    subjectWasDay = subject == null; // UtteranceSubject.day.toJson() is null
    return Stream.fromIterable(_events);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}

const _resultData =
    '{"conversation_id":"conv-9","user_event_id":"u1","agent_event_id":"a1","reply":"Zrobione."}';

void main() {
  test('a result answers with the reply and the conversation id', () async {
    final repo = FakeChatRepository([
      const SseEvent(event: 'tool_use', data: '{"tool":"x"}'),
      const SseEvent(event: 'result', data: _resultData),
    ]);
    final c = QuickAskController(repo);

    c.ask('co dziś?');
    await Future<void>.delayed(Duration.zero);

    expect(repo.streamCalls, 1);
    expect(repo.lastContent, 'co dziś?');
    expect(repo.subjectWasDay, isTrue);
    final s = c.currentState;
    expect(s, isA<QuickAnswered>());
    expect((s as QuickAnswered).reply, 'Zrobione.');
    expect(s.conversationId, 'conv-9');
    c.dispose();
  });

  test('an error surfaces its message and keeps the text', () async {
    final repo = FakeChatRepository(
        [const SseEvent(event: 'error', data: '{"error":"boom"}')]);
    final c = QuickAskController(repo);

    c.ask('cześć');
    await Future<void>.delayed(Duration.zero);

    final s = c.currentState;
    expect(s, isA<QuickAskError>());
    expect((s as QuickAskError).message, 'boom');
    expect(s.pending, 'cześć');
    c.dispose();
  });

  test('an empty question does nothing', () async {
    final repo = FakeChatRepository([]);
    final c = QuickAskController(repo);

    c.ask('   ');
    await Future<void>.delayed(Duration.zero);

    expect(repo.streamCalls, 0);
    expect(c.currentState, isA<QuickIdle>());
    c.dispose();
  });

  test('reset returns to idle', () async {
    final repo = FakeChatRepository(
        [const SseEvent(event: 'error', data: '{"error":"x"}')]);
    final c = QuickAskController(repo);
    c.ask('x');
    await Future<void>.delayed(Duration.zero);
    expect(c.currentState, isA<QuickAskError>());
    c.reset();
    expect(c.currentState, isA<QuickIdle>());
    c.dispose();
  });
}
