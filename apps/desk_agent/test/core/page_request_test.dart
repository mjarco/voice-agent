import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';

/// Every page of the window written down as data and read back (Z2 D2).
void main() {
  Map<String, Object?> roundTrip(PageRequest r) {
    final read = PageRequest.fromJson(jsonDecode(jsonEncode(r.toJson())));
    expect(read, isNotNull, reason: r.kind);
    expect(read!.kind, r.kind);
    return read.toJson();
  }

  test('every kind of page is read back as it was written', () {
    final conversation = Conversation(
      conversationId: 'c1',
      sessionId: 's1',
      status: ConversationStatus.open,
      createdAt: DateTime(2026, 12, 27),
      eventCount: 2,
    );
    final pages = <PageRequest>[
      const MatterPageRequest('m1', taskId: 't1'),
      const MatterPageRequest('m2'),
      const TalkPageRequest(
        text: 'O zadaniu: ',
        matterId: 'm1',
        matterTitle: 'Dom',
      ),
      const TalkPageRequest(diet: true),
      const TalkPageRequest(),
      ConversationPageRequest(conversation),
      const ConversationByIdPageRequest('c2'),
      const RoutinePageRequest('r1', fromMatterId: 'm1'),
      const RoutinesPageRequest(),
      const MenuPageRequest(),
      const RecipesPageRequest(),
      const RecipePageRequest('p1'),
      const TargetPageRequest(),
      const FolderPageRequest(''),
      const FolderPageRequest('docs/a'),
      const FilePageRequest('docs/a/b.md', edit: true),
      const SettingsPageRequest(),
    ];
    for (final p in pages) {
      expect(roundTrip(p), p.toJson(), reason: p.kind);
    }
  });

  test('what is only for the moment is not written down', () {
    // A first message would be sent again after a restart.
    expect(const MatterPageRequest('m1', startTalk: 'Cześć').toJson(), {
      'kind': 'matter',
      'id': 'm1',
    });
    // A file in its editor opens to read.
    expect(const FilePageRequest('a.md', edit: true).toJson(), {
      'kind': 'file',
      'path': 'a.md',
    });
  });

  test('a conversation comes back by its id', () {
    final read = PageRequest.fromJson({'kind': 'conversation', 'id': 'c9'});
    expect(read, isA<ConversationByIdPageRequest>());
    expect((read! as ConversationByIdPageRequest).conversationId, 'c9');
  });

  test('an unknown or damaged page is null', () {
    expect(PageRequest.fromJson({'kind': 'hologram'}), isNull);
    expect(PageRequest.fromJson({'kind': 'matter'}), isNull);
    expect(PageRequest.fromJson('matter'), isNull);
    expect(PageRequest.fromJson(null), isNull);
  });

  test('a lasting page keeps nothing for the moment', () {
    var closed = 0;
    final m = const MatterPageRequest(
      'm1',
      startTalk: 'Wyślij',
      taskId: 't',
    ).lasting;
    expect(m, isA<MatterPageRequest>());
    expect((m as MatterPageRequest).startTalk, isNull);
    expect(m.taskId, 't');
    final f =
        FilePageRequest('a.md', edit: true, onClosed: () => closed++).lasting
            as FilePageRequest;
    expect(f.edit, isFalse);
    expect(f.onClosed, isNull);
    final c = Conversation(
      conversationId: 'c1',
      sessionId: 's1',
      status: ConversationStatus.open,
      createdAt: DateTime(2026, 12, 27),
      eventCount: 1,
    );
    final kept = ConversationPageRequest(c, onClosed: () => closed++).lasting;
    expect((kept as ConversationPageRequest).conversation, same(c));
    expect(kept.onClosed, isNull);
    expect(closed, 0);
  });

  testWidgets('a draft named by PA is the conversation from then on', (
    tester,
  ) async {
    // Review of Z2, finding 2: the tab keeps the thread, not an empty draft.
    final pages = SectionPages();
    var told = 0;
    pages.addListener(() => told++);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Navigator(
          key: nav,
          observers: [pages.observerOf(DeskSection.rozmowy)],
          onGenerateRoute: (_) =>
              MaterialPageRoute<void>(builder: (_) => const Text('list')),
        ),
      ),
    );
    nav.currentState!.push(
      deskPageRoute<void>(const TalkPageRequest(), (_) => const Text('draft')),
    );
    await tester.pumpAndSettle();
    expect(pages.of(DeskSection.rozmowy).single, isA<TalkPageRequest>());
    final before = told;

    final page = tester.element(find.text('draft'));
    expect(
      renameDeskPage(page, const ConversationByIdPageRequest('c1')),
      isTrue,
    );
    pages.renamed();
    final now = pages.of(DeskSection.rozmowy).single;
    expect((now as ConversationByIdPageRequest).conversationId, 'c1');
    expect(told, before + 1);
    // A page that is not a page of the window is not renamed.
    expect(
      renameDeskPage(
        tester.element(find.text('list', skipOffstage: false)),
        const ConversationByIdPageRequest('c2'),
      ),
      isFalse,
    );
  });
}
