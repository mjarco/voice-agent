import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/features/conversations/conversation_starter.dart';

class _Chat implements ChatRepository {
  _Chat(this.events);
  final List<SseEvent> events;
  Map<String, dynamic>? subject;
  String? content;

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) {
    this.subject = subject;
    this.content = content;
    return Stream.fromIterable(events);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used');
}

const _request = ConversationRequest(matterId: 'm1', starter: 'Triaż: start');

void main() {
  test('the first line goes on the matter and the conversation is handed back',
      () async {
    final chat = _Chat([
      const SseEvent(event: 'tool_use', data: '{}'),
      const SseEvent(
          event: 'result',
          data:
              '{"conversation_id":"c7","user_event_id":"u","agent_event_id":"a","reply":"Co dalej?"}'),
    ]);
    final s = ConversationStarter(chat);
    s.start(_request);
    expect(s.currentState, isA<Starting>());
    await pumpEventQueue();

    expect(chat.content, 'Triaż: start');
    expect(chat.subject.toString(), contains('m1'));
    final started = s.currentState as Started;
    expect(started.conversation.conversationId, 'c7');
    expect(started.conversation.matterId, 'm1');
    expect(started.conversation.onMatter, isTrue);
  });

  test('an error event fails with PA\'s message', () async {
    final s = ConversationStarter(_Chat([
      const SseEvent(event: 'error', data: '{"error":"matter not found"}'),
    ]));
    s.start(_request);
    await pumpEventQueue();
    expect((s.currentState as StartFailed).message, 'matter not found');
  });

  test('a stream that ends without a result fails', () async {
    final s = ConversationStarter(_Chat(const []));
    s.start(_request);
    await pumpEventQueue();
    expect(s.currentState, isA<StartFailed>());
  });
}
