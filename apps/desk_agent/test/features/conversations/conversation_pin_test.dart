import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/pin_writer.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/pin_writer_provider.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

import '../pins/pin_fakes.dart';

class _Chat implements ChatRepository {
  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async => [
    ConversationEvent.fromMap({
      'event_id': 'e1',
      'conversation_id': 'c1',
      'sequence': 1,
      'role': 'user',
      'content': 'Jaki jest kod do bramy?',
      'received_at': '2026-12-22T09:00:00Z',
    }),
    ConversationEvent.fromMap({
      'event_id': 'e2',
      'conversation_id': 'c1',
      'sequence': 2,
      'role': 'agent',
      'content': 'Kod do bramy to 1234#.',
      'received_at': '2026-12-22T09:00:05Z',
    }),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

final _conversation = Conversation.fromMap({
  'conversation_id': 'c1',
  'session_id': 's1',
  'status': 'open',
  'created_at': '2026-12-22T09:00:00Z',
  'event_count': 2,
  'first_message_preview': 'Jaki jest kod do bramy?',
  'channel': 'chat',
});

Widget _host(PinWriter writer, ProviderContainer container) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ConversationDetailScreen(conversation: _conversation),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

ProviderContainer _container(PinWriter writer) => ProviderContainer(
  overrides: [
    chatRepositoryProvider.overrideWithValue(_Chat()),
    deskPinWriterProvider.overrideWithValue(writer),
  ],
);

Future<void> _open(
  WidgetTester t,
  PinWriter writer,
  ProviderContainer c,
) async {
  await t.pumpWidget(_host(writer, c));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('only the agent\'s message carries a pin button', (t) async {
    final writer = FakePinWriter(FakePinsRepository(const []));
    final c = _container(writer);
    addTearDown(c.dispose);
    await _open(t, writer, c);
    expect(find.byKey(const Key('pin-message-e2')), findsOneWidget);
    expect(find.byKey(const Key('pin-message-e1')), findsNothing);
  });

  testWidgets('a pin takes PA\'s name, is sent by identity, and is marked', (
    t,
  ) async {
    final writer = FakePinWriter(
      FakePinsRepository(const []),
      proposal: 'Kod do bramy',
    );
    final c = _container(writer);
    addTearDown(c.dispose);
    await _open(t, writer, c);
    await t.tap(find.byKey(const Key('pin-message-e2')));
    await t.pumpAndSettle();
    expect(writer.suggested.single, ('c1', 'e2'));
    expect(find.byKey(const Key('pin-message-dialog')), findsOneWidget);
    expect(find.text('Kod do bramy'), findsOneWidget);
    await t.tap(find.byKey(const Key('pin-message-confirm')));
    await t.pumpAndSettle();
    final sent = writer.pinned.single;
    expect(
      (sent.conversationId, sent.eventId, sent.name),
      ('c1', 'e2', 'Kod do bramy'),
    );
    expect(find.text('Przypięto jako „Kod do bramy”'), findsOneWidget);
    final button = t.widget<IconButton>(
      find.byKey(const Key('pin-message-e2')),
    );
    expect(button.onPressed, isNull, reason: 'pinned once in this sitting');
  });

  testWidgets('"Pinezki" on the snackbar opens the section', (t) async {
    final writer = FakePinWriter(FakePinsRepository(const []));
    final c = _container(writer);
    addTearDown(c.dispose);
    await _open(t, writer, c);
    await t.tap(find.byKey(const Key('pin-message-e2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-message-confirm')));
    await t.pumpAndSettle();
    await t.tap(find.text('Pinezki'));
    await t.pumpAndSettle();
    expect(c.read(selectedSectionProvider), DeskSection.pinezki);
    expect(find.text('open'), findsOneWidget, reason: 'back on the shell');
  });

  testWidgets('cancel pins nothing', (t) async {
    final writer = FakePinWriter(FakePinsRepository(const []));
    final c = _container(writer);
    addTearDown(c.dispose);
    await _open(t, writer, c);
    await t.tap(find.byKey(const Key('pin-message-e2')));
    await t.pumpAndSettle();
    await t.tap(find.text('Anuluj'));
    await t.pumpAndSettle();
    expect(writer.pinned, isEmpty);
    final button = t.widget<IconButton>(
      find.byKey(const Key('pin-message-e2')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a refusal shows PA\'s message', (t) async {
    final writer = FakePinWriter(
      FakePinsRepository(const []),
      refuse: PinRefusedException(
        'name_taken',
        'Pinezka „Propozycja” już istnieje, wybierz inny tytuł',
      ),
    );
    final c = _container(writer);
    addTearDown(c.dispose);
    await _open(t, writer, c);
    await t.tap(find.byKey(const Key('pin-message-e2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pin-message-confirm')));
    await t.pumpAndSettle();
    expect(find.textContaining('już istnieje'), findsOneWidget);
  });
}
