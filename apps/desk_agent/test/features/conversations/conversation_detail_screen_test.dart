import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/testing/fake_shopping_proposals.dart';

import 'package:desk_agent/core/shopping_proposals_provider.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
import '../../app/keys.dart';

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

Widget _host(ChatRepository repo, {FakeShoppingProposals? proposals}) {
  return ProviderScope(
    overrides: [
      chatRepositoryProvider.overrideWithValue(repo),
      deskShoppingProposalsProvider
          .overrideWithValue(proposals ?? FakeShoppingProposals()),
    ],
    child: MaterialApp(
      home: DeskKeys(
        child: ConversationDetailScreen(conversation: _conversation),
      ),
    ),
  );
}

void main() {
  testWidgets('⌘⇧C copies the agent\'s last answer; ⌘L puts the cursor back '
      'in the field (A24 D3)', (t) async {
    final copied = mockClipboardWrites(t);
    await t.pumpWidget(_host(FakeChatRepository(events: _events)));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.keyC, meta: true, shift: true);
    expect(copied, ['Dodałem mleko i chleb do listy zakupów.']);
    expect(find.text('Skopiowano odpowiedź agenta'), findsNothing,
        reason: 'no app messenger key in this host');

    final field =
        t.widget<TextField>(find.byKey(const Key('conversation-input')));
    field.focusNode!.unfocus();
    await t.pump();
    await press(t, LogicalKeyboardKey.keyL, meta: true);
    expect(field.focusNode!.hasFocus, isTrue);
  });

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

  testWidgets('a proposal stands under the reply to its message', (t) async {
    final proposals = FakeShoppingProposals()
      ..rows = [
        sampleProposal(id: 'p1', text: 'mleko', userEventId: 'e1'),
        sampleProposal(
            id: 'p2', text: 'chleb', userEventId: 'e1', state: 'accepted'),
        // Its message is not in this conversation: not shown.
        sampleProposal(id: 'p3', text: 'masło', userEventId: 'x'),
      ];
    await t.pumpWidget(
        _host(FakeChatRepository(events: _events), proposals: proposals));
    await t.pumpAndSettle();
    expect(proposals.lastConversationId, 'c1');
    final reply = t.getTopLeft(
        find.text('Dodałem mleko i chleb do listy zakupów.'));
    final card = t.getTopLeft(find.text('Dodać do zakupów: mleko'));
    expect(card.dy, greaterThan(reply.dy));
    expect(find.text('dodane'), findsOneWidget);
    expect(find.textContaining('masło'), findsNothing);
    expect(find.byKey(const Key('shopping-proposal-accept-p2')), findsNothing);
  });

  testWidgets('accept and skip answer the proposal and read it again',
      (t) async {
    final proposals = FakeShoppingProposals()
      ..rows = [
        sampleProposal(id: 'p1', text: 'mleko', userEventId: 'e1'),
        sampleProposal(id: 'p2', text: 'chleb', userEventId: 'e1'),
      ];
    proposals.onAnswer = () => proposals.rows = [
          for (final p in proposals.rows)
            p.id == 'p1'
                ? p.withState('accepted')
                : (proposals.skipped.contains(p.id)
                    ? p.withState('skipped')
                    : p),
        ];
    await t.pumpWidget(
        _host(FakeChatRepository(events: _events), proposals: proposals));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-proposal-accept-p1')));
    await t.pumpAndSettle();
    expect(proposals.accepted, ['p1']);
    expect(find.text('dodane'), findsOneWidget);
    await t.tap(find.byKey(const Key('shopping-proposal-skip-p2')));
    await t.pumpAndSettle();
    expect(proposals.skipped, ['p2']);
    expect(find.text('pominięte'), findsOneWidget);
  });
}
