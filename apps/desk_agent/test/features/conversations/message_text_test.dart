import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/testing/fake_shopping_proposals.dart';

import 'package:desk_agent/core/shopping_proposals_provider.dart';
import 'package:desk_agent/features/common/message_text.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

class _Chat implements ChatRepository {
  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async => [
    ConversationEvent.fromMap({
      'event_id': 'e1',
      'conversation_id': 'c1',
      'sequence': 1,
      'role': 'user',
      'content': 'Co kupić na **obiad**?',
      'received_at': '2026-12-22T09:00:00Z',
    }),
    ConversationEvent.fromMap({
      'event_id': 'e2',
      'conversation_id': 'c1',
      'sequence': 2,
      'role': 'agent',
      'content': '<lang xml:lang="pl-PL">Na obiad</lang> kup:\n\n'
          '- **kurczaka**\n- ryż\n\nSmacznego.',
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
  'first_message_preview': 'Co kupić na obiad?',
});

Widget _host() => ProviderScope(
  overrides: [
    chatRepositoryProvider.overrideWithValue(_Chat()),
    deskShoppingProposalsProvider.overrideWithValue(FakeShoppingProposals()),
  ],
  child: MaterialApp(home: ConversationDetailScreen(conversation: _conversation)),
);

/// Records what goes to the clipboard.
List<String> mockClipboard(WidgetTester t) {
  final copied = <String>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    },
  );
  addTearDown(() => t.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));
  return copied;
}

void main() {
  testWidgets('the agent answer renders as markdown, the owner text as typed '
      '(A18 D2)', (t) async {
    await t.pumpWidget(_host());
    await t.pumpAndSettle();

    // The agent's answer: markdown, the SSML marks gone, no stars left.
    final answer = find.byType(MarkdownBody);
    expect(answer, findsOneWidget);
    expect(
      find.descendant(of: answer, matching: find.textContaining('kurczaka')),
      findsOneWidget,
    );
    expect(find.textContaining('**'), findsOneWidget); // the owner's only
    expect(find.textContaining('<lang'), findsNothing);
    expect(find.textContaining('Na obiad kup:'), findsOneWidget);
    // The owner's text is shown as typed, not as markdown.
    expect(find.text('Co kupić na **obiad**?'), findsOneWidget);
  });

  testWidgets('every bubble text selects with the mouse (A18 D2)', (t) async {
    await t.pumpWidget(_host());
    await t.pumpAndSettle();

    // Both texts sit in a selection area of their own bubble.
    expect(
      find.ancestor(
        of: find.text('Co kupić na **obiad**?'),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: find.byType(MarkdownBody), matching: find.byType(SelectionArea)),
      findsOneWidget,
    );
  });

  test('copy takes the markdown source without SSML marks', () {
    expect(
      messageForCopy('<lang xml:lang="pl">Hej</lang> **ty**', markdown: true),
      'Hej **ty**',
    );
    expect(messageForCopy('<b>moje</b>', markdown: false), '<b>moje</b>');
  });

  testWidgets('each bubble copies its whole message (A18 D3)', (t) async {
    final copied = mockClipboard(t);
    await t.pumpWidget(_host());
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('copy-message-e2')));
    await t.pump();
    expect(copied, ['Na obiad kup:\n\n- **kurczaka**\n- ryż\n\nSmacznego.']);
    // The icon says it worked, then turns back.
    expect(find.byTooltip('Skopiowano'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    expect(find.byTooltip('Skopiowano'), findsNothing);

    await t.tap(find.byKey(const Key('copy-message-e1')));
    await t.pump();
    expect(copied.last, 'Co kupić na **obiad**?');
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the turns stay readable to VoiceOver beside the field '
      '(A18 D6)', (t) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(_host());
    await t.pumpAndSettle();

    // The field is a node of its own, not the whole page.
    final field = t.getSemantics(find.byKey(const Key('conversation-input')));
    expect(field.rect.height, lessThan(200));
    expect(field.getSemanticsData().flagsCollection.isTextField, isTrue);
    expect(find.bySemanticsLabel(RegExp('Smacznego')), findsOneWidget);
    semantics.dispose();
  });
}
