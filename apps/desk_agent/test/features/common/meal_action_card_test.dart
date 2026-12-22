import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';

import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/menu_bar/menu_bar_popover.dart';
import 'package:desk_agent/features/today/today_providers.dart';

import '../diet/fake_diet_repository.dart';

/// The `result` frame of a reply that logged a meal (ADR-API-127).
String _result({required String conversationId, required String agentEventId}) =>
    jsonEncode({
      'conversation_id': conversationId,
      'user_event_id': 'u2',
      'agent_event_id': agentEventId,
      'reply': 'Zapisałem jajecznicę.',
      'actions': [
        {
          'kind': 'meal_logged',
          'meal': {
            'id': 'meal-9',
            'name': 'Jajecznica',
            'day': '2026-12-22',
            'time': '08:40',
            'kcal': 450,
            'kcal_low': 400,
            'kcal_high': 500,
          },
          'day': {'left_kcal': 1350, 'warning': ''},
        },
        {
          'kind': 'utterance_queued',
          'queued': {'id': 'q1', 'said': 'na wieczór'},
        },
      ],
    });

ConversationEvent _event(String id, String role, String content, int seq) =>
    ConversationEvent.fromMap({
      'event_id': id,
      'conversation_id': 'c1',
      'sequence': seq,
      'role': role,
      'content': content,
      'received_at': '2026-12-22T09:00:0${seq}Z',
    });

class _Chat implements ChatRepository {
  final events = <ConversationEvent>[_event('u1', 'user', 'Dzień dobry', 1)];

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async =>
      [...events];

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) async* {
    events
      ..add(_event('u2', 'user', content, 2))
      ..add(_event('a2', 'agent', 'Zapisałem jajecznicę.', 3));
    yield SseEvent(
        event: 'result',
        data: _result(conversationId: 'c1', agentEventId: 'a2'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Today implements TodayRepository {
  int reads = 0;
  @override
  Future<TodayView> fetchToday() async {
    reads++;
    return TodayView.fromMap({
      'day': '2026-12-22',
      'agenda': {'items': [], 'line': ''},
      'matters': {'items': []},
      'shopping': {'to_buy': 0, 'line': ''},
      'food': {'line': ''},
    });
  }

  @override
  Future<void> run(TodayAction action) async {}
}

final _conversation = Conversation.fromMap({
  'conversation_id': 'c1',
  'session_id': 's1',
  'status': 'open',
  'created_at': '2026-12-22T09:00:00Z',
  'event_count': 1,
  'first_message_preview': 'Dzień dobry',
  'channel': 'voice',
});

void main() {
  late FakeDietRepository diet;
  late _Chat chat;
  late _Today today;

  setUp(() {
    diet = FakeDietRepository();
    chat = _Chat();
    today = _Today();
  });

  Widget host(Widget home) => ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(chat),
          dietRepositoryProvider.overrideWithValue(diet),
          todayRepositoryProvider.overrideWithValue(today),
        ],
        child: MaterialApp(home: home),
      );

  Future<void> sendInConversation(WidgetTester t) async {
    await t.pumpWidget(host(ConversationDetailScreen(conversation: _conversation)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'zjadłem jajecznicę');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
  }

  group('in a conversation', () {
    testWidgets('a meal the reply logged stands under it', (t) async {
      await sendInConversation(t);
      expect(find.text('Zapisałem jajecznicę.'), findsOneWidget);
      expect(find.text('✓ Jajecznica · 08:40'), findsOneWidget);
      expect(find.text('450 (400–500) kcal · zostało 1350'), findsOneWidget);
      // The card stands below the reply.
      expect(t.getTopLeft(find.byKey(const Key('meal-action-meal-9'))).dy,
          greaterThan(t.getTopLeft(find.text('Zapisałem jajecznicę.')).dy));
      // Only the meal has a card.
      expect(find.byType(Card), findsOneWidget);
    });

    testWidgets('Cofnij removes the meal and settles the card', (t) async {
      await sendInConversation(t);
      final container = ProviderScope.containerOf(
          t.element(find.byType(ConversationDetailScreen)));
      final before = container.read(dietWritesProvider);
      await t.tap(find.byKey(const Key('meal-action-undo-meal-9')));
      await t.pumpAndSettle();
      expect(diet.calls, ['removeMeal meal-9']);
      expect(find.text('Cofnięte'), findsOneWidget);
      expect(find.byKey(const Key('meal-action-undo-meal-9')), findsNothing);
      expect(container.read(dietWritesProvider), before + 1);
    });

    testWidgets('Popraw opens the correction and sends what changed',
        (t) async {
      await sendInConversation(t);
      await t.tap(find.byKey(const Key('meal-action-correct-meal-9')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('correction-kcal')), '480');
      await t.tap(find.byKey(const Key('correction-save')));
      await t.pumpAndSettle();
      expect(diet.calls, ['editMeal meal-9']);
      expect(diet.editArgs.single['kcal'], 480);
      expect(find.text('Poprawione'), findsOneWidget);
    });

    testWidgets('a reply that logged a meal has the day read again',
        (t) async {
      await t.pumpWidget(
          host(ConversationDetailScreen(conversation: _conversation)));
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(
          t.element(find.byType(ConversationDetailScreen)));
      expect(container.read(dietWritesProvider), 0);
      await t.enterText(find.byType(TextField), 'zjadłem jajecznicę');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      expect(container.read(dietWritesProvider), 1);
    });
  });

  testWidgets('in the menu-bar window, the card stands under the answer',
      (t) async {
    await t.pumpWidget(host(const MenuBarPopover()));
    await t.pumpAndSettle();
    final readsBefore = today.reads;
    await t.enterText(find.byType(TextField), 'zjadłem jajecznicę');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
    expect(find.text('Zapisałem jajecznicę.'), findsOneWidget);
    expect(find.byKey(const Key('meal-action-meal-9')), findsOneWidget);
    // Dziś (the status line) is read again after the meal.
    expect(today.reads, greaterThan(readsBefore));
    await t.tap(find.byKey(const Key('meal-action-undo-meal-9')));
    await t.pumpAndSettle();
    expect(diet.calls, ['removeMeal meal-9']);
  });
}
