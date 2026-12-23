import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/common/meal_action_card.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';

import 'fake_diet_repository.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
import '../../app/keys.dart';

class _Tokens implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

/// Counts the reads of the day, to see a logged meal read it again.
class _Diet extends FakeDietRepository {
  _Diet() : super(value: _day);
  int reads = 0;

  @override
  Future<DietDay> day(String day) {
    reads++;
    return super.day(day);
  }
}

final _day = DietDay.fromMap({
  'day': '2026-12-23',
  'meals': [
    {
      'id': 'm1',
      'day': '2026-12-23',
      'time': '08:30',
      'name': 'Owsianka',
      'estimate': {'kcal': 420},
    },
  ],
  'eaten': {'kcal': 420},
  'warning': '',
  'planned': <Object>[],
});

/// The `result` frame of a reply that logged a meal (ADR-API-127).
final _mealResult = jsonEncode({
  'conversation_id': 'c-diet',
  'user_event_id': 'u1',
  'agent_event_id': 'a1',
  'reply': 'Zapisałem **jabłko**.',
  'actions': [
    {
      'kind': 'meal_logged',
      'meal': {
        'id': 'meal-7',
        'name': 'Jabłko',
        'day': '2026-12-23',
        'time': '10:00',
        'kcal': 80,
        'kcal_low': 70,
        'kcal_high': 90,
      },
      'day': {'left_kcal': 1500, 'warning': ''},
    },
  ],
});

class _Chat implements ChatRepository {
  _Chat(this.events);

  /// What the next ask streams; null keeps it open (an answer in flight).
  final List<SseEvent>? events;
  final contents = <String>[];
  final subjects = <Map<String, dynamic>?>[];

  @override
  Stream<SseEvent> streamChat({
    required String sessionId,
    required String content,
    required String idempotencyKey,
    String? model,
    String? backend,
    Map<String, dynamic>? subject,
  }) {
    contents.add(content);
    subjects.add(subject);
    final e = events;
    return e == null
        ? StreamController<SseEvent>().stream
        : Stream.fromIterable(e);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}

Future<Widget> _host({required _Diet diet, required _Chat chat}) async {
  SharedPreferences.setMockInitialValues(
      {'pa_api_base_url': 'http://host:8898/api/v1'});
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: _Tokens(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      dietRepositoryProvider.overrideWithValue(diet),
      chatRepositoryProvider.overrideWithValue(chat),
    ],
    child: const MaterialApp(
      home: DeskKeys(child: Scaffold(body: DietScreen())),
    ),
  );
}

TextField _field(WidgetTester t) =>
    t.widget<TextField>(find.byKey(const Key('diet-field')));

void main() {
  testWidgets('a line sent from the field goes to the diet agent; the reply '
      'and the meal card stand under it, and the day is read again (A19 D2)',
      (t) async {
    // The desk window's size, so the day shows under the answer.
    t.view.physicalSize = const Size(1180, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final diet = _Diet();
    final chat = _Chat([SseEvent(event: 'result', data: _mealResult)]);
    await t.pumpWidget(await _host(diet: diet, chat: chat));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('diet-answer')), findsNothing);
    final readsBefore = diet.reads;

    await t.enterText(find.byKey(const Key('diet-field')), 'zjadłem jabłko');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();

    expect(chat.contents, ['zjadłem jabłko']);
    expect(chat.subjects.single, {'kind': 'diet'});
    // The line sent, the reply as markdown (no stars), the meal's card.
    expect(find.text('zjadłem jabłko'), findsOneWidget);
    expect(find.textContaining('Zapisałem'), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
    expect(find.byType(MealActionCard), findsOneWidget);
    expect(find.textContaining('Jabłko'), findsWidgets);
    // The field is empty again; the day below was read again.
    expect(_field(t).controller!.text, isEmpty);
    expect(diet.reads, greaterThan(readsBefore));
    expect(find.text('Owsianka'), findsOneWidget);

    await t.tap(find.byKey(const Key('diet-answer-close')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('diet-answer')), findsNothing);
  });

  testWidgets('⌘L puts the cursor in the field, ⌘⇧C copies the answer, ⌘N '
      'opens Inny posiłek (A24 D3)', (t) async {
    t.view.physicalSize = const Size(1180, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final copied = mockClipboardWrites(t);
    final chat = _Chat([SseEvent(event: 'result', data: _mealResult)]);
    await t.pumpWidget(await _host(diet: _Diet(), chat: chat));
    await t.pumpAndSettle();

    await press(t, LogicalKeyboardKey.keyL, meta: true);
    expect(_field(t).focusNode!.hasFocus, isTrue);
    await t.enterText(find.byKey(const Key('diet-field')), 'zjadłem jabłko');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();

    await press(t, LogicalKeyboardKey.keyC, meta: true, shift: true);
    expect(copied, ['Zapisałem **jabłko**.']);

    await press(t, LogicalKeyboardKey.keyN, meta: true);
    expect(find.text('Dodaj posiłek'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('an error shows under the field and puts the line back',
      (t) async {
    final chat =
        _Chat([const SseEvent(event: 'error', data: '{"error":"boom"}')]);
    await t.pumpWidget(await _host(diet: _Diet(), chat: chat));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('diet-field')), 'obiad 700 kcal');
    await t.tap(find.byKey(const Key('diet-field-send')));
    await t.pumpAndSettle();

    expect(find.text('boom'), findsOneWidget);
    expect(_field(t).controller!.text, 'obiad 700 kcal');
  });

  testWidgets('while the agent answers, send turns into stop; stop puts the '
      'line back', (t) async {
    final chat = _Chat(null);
    await t.pumpWidget(await _host(diet: _Diet(), chat: chat));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const Key('diet-field')), 'kolacja');
    await t.tap(find.byKey(const Key('diet-field-send')));
    await t.pump();
    expect(find.text('Wysyłam…'), findsOneWidget);
    expect(find.byKey(const Key('diet-field-send')), findsNothing);

    await t.tap(find.byKey(const Key('diet-field-stop')));
    await t.pump();
    expect(find.text('Zatrzymane.'), findsOneWidget);
    expect(_field(t).controller!.text, 'kolacja');
    expect(find.byKey(const Key('diet-field-send')), findsOneWidget);
  });

  testWidgets('Rozmawiaj dalej asks for that diet conversation beside the '
      'rail; the answer leaves the field (A19 D3)', (t) async {
    t.view.physicalSize = const Size(1180, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final diet = _Diet();
    final chat = _Chat([SseEvent(event: 'result', data: _mealResult)]);
    await t.pumpWidget(await _host(diet: diet, chat: chat));
    await t.pumpAndSettle();
    final container =
        ProviderScope.containerOf(t.element(find.byType(DietScreen)));

    await t.enterText(find.byKey(const Key('diet-field')), 'zjadłem jabłko');
    await t.tap(find.byKey(const Key('diet-field-send')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('diet-answer-continue')));
    await t.pumpAndSettle();

    final request = container.read(pageRequestProvider);
    expect(request, isA<ConversationPageRequest>());
    final c = (request! as ConversationPageRequest).conversation;
    expect(c.conversationId, 'c-diet');
    expect(c.subject, 'diet');
    expect(c.firstMessagePreview, 'zjadłem jabłko');
    expect(find.byKey(const Key('diet-answer')), findsNothing);
    // Back from the thread reads the day again.
    final reads = diet.reads;
    request.onClosed!();
    await t.pumpAndSettle();
    expect(diet.reads, greaterThan(reads));
  });
}
