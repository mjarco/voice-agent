import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/testing/fake_shopping_proposals.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/shopping_proposals_provider.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import '../../app/keys.dart';

class _Chat implements ChatRepository {
  _Chat(this.events);
  final List<ConversationEvent> events;

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async =>
      events;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

final _conversation = Conversation.fromMap({
  'conversation_id': 'c1',
  'session_id': 's1',
  'status': 'open',
  'created_at': '2026-12-23T09:00:00Z',
  'event_count': 3,
  'first_message_preview': 'Pytanie',
  'channel': 'desk',
});

ConversationEvent _event(int n, String role, String content) =>
    ConversationEvent.fromMap({
      'event_id': 'e$n',
      'conversation_id': 'c1',
      'sequence': n,
      'role': role,
      'content': content,
      'received_at': '2026-12-23T09:00:${n.toString().padLeft(2, '0')}Z',
    });

final _short = [
  _event(1, 'user', 'Pytanie'),
  _event(2, 'agent', 'Pierwsza odpowiedź'),
  _event(3, 'user', 'Drugie pytanie'),
];

/// The thread pushed over a page, as Rozmowy opens it.
Widget _host(List<ConversationEvent> events) => ProviderScope(
  overrides: [
    chatRepositoryProvider.overrideWithValue(_Chat(events)),
    deskShoppingProposalsProvider.overrideWithValue(FakeShoppingProposals()),
  ],
  child: MaterialApp(
    // The section's own navigator under the window's keys, as in the app.
    home: DeskKeys(
      child: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ConversationDetailScreen(conversation: _conversation),
                  ),
                ),
                child: const Text('lista rozmów'),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester t, List<ConversationEvent> events) async {
  await t.pumpWidget(_host(events));
  await t.tap(find.text('lista rozmów'));
  await t.pumpAndSettle();
}

KeyListController _list(WidgetTester t) =>
    KeyListScope.maybeOf(t.element(find.byType(KeyRow).first))!;

String? _at(WidgetTester t) => _list(t).current?.widget.id;

FocusNode _field(WidgetTester t) =>
    t.widget<TextField>(find.byKey(const Key('conversation-input'))).focusNode!;

void main() {
  testWidgets('↑ in the empty field enters the history at the newest '
      'message; ↑ ↓ walk it; ↓ past the end gives the field back (A33)', (
    t,
  ) async {
    await _open(t, _short);
    expect(_field(t).hasFocus, isTrue);
    expect(_at(t), isNull);

    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e3');
    expect(_field(t).hasFocus, isFalse);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e2');
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e1');
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(_at(t), 'turn-e3');
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(_at(t), isNull);
    expect(_field(t).hasFocus, isTrue);
  });

  testWidgets('back in the field (⌘L) the cursor leaves the history: ↑ '
      'starts again at the newest message (review of A33)', (t) async {
    await _open(t, _short);
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e1');
    await press(t, LogicalKeyboardKey.keyL, meta: true);
    expect(_field(t).hasFocus, isTrue);
    expect(_at(t), isNull);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e3');
  });

  testWidgets('scrolled up by hand, ↑ in the field still goes to the '
      'newest message', (t) async {
    t.view.physicalSize = const Size(900, 500);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final events = [
      for (var i = 1; i <= 30; i++)
        _event(i, i.isOdd ? 'user' : 'agent', 'Wiadomość $i\n\nciąg dalszy'),
    ];
    await _open(t, events);
    final scroll = Scrollable.of(t.element(find.text('Wiadomość 30'))).position;
    scroll.jumpTo(0);
    await t.pumpAndSettle();
    _field(t).requestFocus();
    await t.pump();
    await press(t, LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    expect(_list(t).current?.widget.id, 'turn-e30');
  });

  testWidgets('⇧↑ in the empty field is not a way into the history', (t) async {
    await _open(t, _short);
    await press(t, LogicalKeyboardKey.arrowUp, shift: true);
    expect(_at(t), isNull);
  });

  testWidgets('↑ in a field with text stays the field\'s own', (t) async {
    await _open(t, _short);
    await t.enterText(find.byKey(const Key('conversation-input')), 'szkic');
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), isNull);
    expect(_field(t).hasFocus, isTrue);
  });

  testWidgets('⌘C copies the message under the cursor (A33)', (t) async {
    final copied = mockClipboardWrites(t);
    await _open(t, _short);
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e2');
    await press(t, LogicalKeyboardKey.keyC, meta: true);
    expect(copied, ['Pierwsza odpowiedź']);
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.keyC, meta: true);
    expect(copied.last, 'Pytanie');
  });

  testWidgets('⌘C in the field is the field\'s: nothing of the history is '
      'copied', (t) async {
    final copied = mockClipboardWrites(t);
    await _open(t, _short);
    await press(t, LogicalKeyboardKey.keyC, meta: true);
    expect(copied, isEmpty);
  });

  testWidgets('Esc on a message gives the field back and stays in the '
      'thread', (t) async {
    await _open(t, _short);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e3');
    await press(t, LogicalKeyboardKey.escape);
    expect(_at(t), isNull);
    expect(_field(t).hasFocus, isTrue);
    expect(find.text('Pytanie'), findsWidgets);
  });

  testWidgets('a long answer is read through: ↑ scrolls up inside it before '
      'the cursor goes on, ↓ down (A33)', (t) async {
    t.view.physicalSize = const Size(900, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final long = List.generate(80, (i) => 'Wiersz odpowiedzi $i').join('\n\n');
    await _open(t, [
      _event(1, 'user', 'Pytanie'),
      _event(2, 'agent', long),
      _event(3, 'user', 'Ostatnie'),
    ]);
    final scroll = Scrollable.of(t.element(find.text('Ostatnie'))).position;

    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e3');
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(_at(t), 'turn-e2');
    final atEnd = scroll.pixels;

    // Up through the answer: the cursor stays on it while it scrolls.
    var presses = 0;
    while (_at(t) == 'turn-e2' && presses < 40) {
      await press(t, LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      presses++;
    }
    expect(presses, greaterThan(2), reason: 'it scrolled before moving on');
    expect(_at(t), 'turn-e1');
    expect(scroll.pixels, lessThan(atEnd));

    // Down: onto the answer at its top, then down through it.
    await press(t, LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(_at(t), 'turn-e2');
    final atTop = scroll.pixels;
    await press(t, LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(_at(t), 'turn-e2');
    expect(scroll.pixels, greaterThan(atTop));
  });
}
