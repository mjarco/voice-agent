import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

class FakeChatRepository implements ChatRepository {
  FakeChatRepository({this.events, this.error});
  final List<ConversationEvent>? events;
  final Object? error;

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async {
    if (error != null) throw error!;
    return events!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this slice');
}

final _conversation = Conversation.fromMap({
  'conversation_id': 'c1',
  'session_id': 's1',
  'status': 'open',
  'created_at': '2026-12-22T09:00:00Z',
  'event_count': 2,
  'first_message_preview': 'Kup mleko i chleb',
  'channel': 'voice',
});

final _events = [
  ConversationEvent.fromMap({
    'event_id': 'e1',
    'conversation_id': 'c1',
    'sequence': 1,
    'role': 'user',
    'content': 'Kup mleko i chleb',
    'received_at': '2026-12-22T09:00:00Z',
  }),
  ConversationEvent.fromMap({
    'event_id': 'e2',
    'conversation_id': 'c1',
    'sequence': 2,
    'role': 'agent',
    'content': 'Dodałem mleko i chleb do listy zakupów.',
    'received_at': '2026-12-22T09:00:05Z',
  }),
];

Widget _host(ChatRepository repo) {
  return ProviderScope(
    overrides: [chatRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(
      home: ConversationDetailScreen(conversation: _conversation),
    ),
  );
}

void main() {
  testWidgets('renders the title and both turns', (t) async {
    await t.pumpWidget(_host(FakeChatRepository(events: _events)));
    await t.pumpAndSettle();
    // The AppBar title plus the first user bubble both carry the preview.
    expect(find.text('Kup mleko i chleb'), findsWidgets);
    expect(find.text('Dodałem mleko i chleb do listy zakupów.'), findsOneWidget);
  });

  testWidgets('an empty conversation shows the no-messages state', (t) async {
    await t.pumpWidget(_host(FakeChatRepository(events: const [])));
    await t.pumpAndSettle();
    expect(find.text('Brak wiadomości.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(
        _host(FakeChatRepository(error: StateError('Brak sieci'))));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
