import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/menu_bar/window_mode.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/agenda_screen.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/menu_bar/menu_bar_popover.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/features/today/today_screen.dart';
import 'package:desk_agent/main.dart';

void main() {
  testWidgets('shell shows the sections and switches on tap', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: DeskAgentApp()));

    // Every section label appears in the rail; Dziś is the default selection.
    for (final s in DeskSection.values) {
      expect(find.text(s.label), findsWidgets);
    }
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      DeskSection.dzis.index,
    );

    // Tapping a section in the rail moves the selection to it.
    await tester.tap(find.text('Miejsca').first);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      DeskSection.miejsca.index,
    );
  });

  testWidgets('a page opened in the full window stays out of the popover',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ));

    // A page pushed from inside the shell (as a thread or a routine is).
    final railContext = tester.element(find.byType(NavigationRail));
    Navigator.of(railContext).push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(
        body: Column(children: [
          Text('Strona w pełnym oknie'),
          TextField(autofocus: true),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Strona w pełnym oknie'), findsOneWidget);

    // The tray switches the window to the popover: the popover shows, not
    // the page (A15 D6).
    container.read(windowModeProvider.notifier).state = DeskWindowMode.popover;
    await tester.pumpAndSettle();
    expect(find.byType(MenuBarPopover), findsOneWidget);
    expect(find.text('Strona w pełnym oknie'), findsNothing);

    // The popover's field has the cursor, though the hidden shell's page
    // had it before (A15 D7).
    await tester.pump();
    final field = tester.widget<TextField>(find.descendant(
        of: find.byType(MenuBarPopover), matching: find.byType(TextField)));
    expect(field.focusNode!.hasFocus, isTrue);

    // Back in the full window, the page is where the owner left it.
    container.read(windowModeProvider.notifier).state = DeskWindowMode.full;
    await tester.pumpAndSettle();
    expect(find.text('Strona w pełnym oknie'), findsOneWidget);
    expect(find.byType(MenuBarPopover), findsNothing);
  });

  testWidgets('a page a section opens stays beside the rail (A18 D1)',
      (tester) async {
    // The window's size, so the rail's settings button is on screen.
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ));
    await tester.pumpAndSettle();

    Future<void> openPage() async {
      Navigator.of(tester.element(find.byType(TodayScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Strona sekcji')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // The page opens in the section's area: the rail is still there, and
    // the page has its own way back.
    await openPage();
    expect(find.text('Strona sekcji').hitTestable(), findsOneWidget);
    expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    // The section already shown, picked again: back to its first screen.
    await tester.tap(find.text('Dziś').first);
    await tester.pumpAndSettle();
    expect(find.text('Strona sekcji'), findsNothing);
    expect(find.byType(TodayScreen), findsOneWidget);

    // Another section drops the page; coming back shows the section fresh.
    await openPage();
    await tester.tap(find.text('Agenda').first);
    await tester.pumpAndSettle();
    expect(find.text('Strona sekcji'), findsNothing);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.agenda);
    await tester.tap(find.text('Dziś').first);
    await tester.pumpAndSettle();
    expect(find.text('Strona sekcji'), findsNothing);
    expect(find.byType(TodayScreen), findsOneWidget);

    // Settings opens beside the rail too.
    await tester.tap(find.byTooltip('Ustawienia'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen).hitTestable(), findsOneWidget);
    expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);

    // A section page is never drawn under the popover either (A15 D6).
    container.read(windowModeProvider.notifier).state = DeskWindowMode.popover;
    await tester.pumpAndSettle();
    expect(find.byType(MenuBarPopover), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
    container.read(windowModeProvider.notifier).state = DeskWindowMode.full;
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen).hitTestable(), findsOneWidget);
  });

  testWidgets('the rail stays in the accessibility tree beside a section '
      '(A18 D5)', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: DeskAgentApp()));
    await tester.pumpAndSettle();

    // A section's route must not block the rail's semantics.
    expect(find.bySemanticsLabel(RegExp('^Agenda')), findsOneWidget);
    expect(find.bySemanticsLabel('Ustawienia'), findsOneWidget);

    // Nor a page the section opens.
    Navigator.of(tester.element(find.byType(TodayScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Strona sekcji')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Agenda')), findsOneWidget);
    expect(find.bySemanticsLabel('Strona sekcji'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a page another section asks for opens beside the rail in the '
      'shown section (A23)', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The matter is still being read: the page shows, without PA.
    final container = ProviderContainer(overrides: [
      matterDetailProvider.overrideWith((ref, id) => Completer<Never>().future),
      matterTasksProvider.overrideWith((ref, id) => Completer<Never>().future),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ));
    await tester.tap(find.text('Agenda').first);
    await tester.pumpAndSettle();

    var closed = 0;
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        MatterPageRequest('m1', onClosed: () => closed++);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // The matter's page, in Agenda's area: the rail stays, Agenda stays
    // selected, and the request is taken.
    expect(find.byType(MatterPage).hitTestable(), findsOneWidget);
    expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.agenda);
    expect(activeTabContainer(container).read(pageRequestProvider), isNull);

    // Back returns to Agenda and lets it read itself again.
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MatterPage), findsNothing);
    expect(find.byType(AgendaScreen), findsOneWidget);
    expect(closed, 1);
  });

  testWidgets('a talk about a commitment opens a new thread beside the rail '
      'with its line in the field, sending nothing (A23)', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ));
    await tester.tap(find.text('Agenda').first);
    await tester.pumpAndSettle();

    var closed = 0;
    activeTabContainer(container).read(pageRequestProvider.notifier).state = TalkPageRequest(
      text: 'O zadaniu „Znaleźć notariusza”: ',
      matterId: 'm1',
      matterTitle: 'Notariusz',
      onClosed: () => closed++,
    );
    await tester.pumpAndSettle();

    // A draft in the matter, beside the rail, in Agenda's area.
    expect(find.byType(ConversationDetailScreen).hitTestable(), findsOneWidget);
    expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.agenda);
    expect(find.text('Sprawa: Notariusz'), findsOneWidget);
    // Nothing sent: the empty thread invites a first message, no answer is
    // being written.
    expect(find.text('Napisz pierwszą wiadomość.'), findsOneWidget);
    expect(find.byKey(const Key('conversation-stop')), findsNothing);
    // The line waits in the field, the cursor after it.
    final field = tester.widget<TextField>(
        find.byKey(const Key('conversation-input')));
    expect(field.controller!.text, 'O zadaniu „Znaleźć notariusza”: ');
    expect(field.controller!.selection,
        const TextSelection.collapsed(offset: 32));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(AgendaScreen), findsOneWidget);
    expect(closed, 1);

    // No matter: a general thread.
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const TalkPageRequest(text: 'O zadaniu „Leki”: ');
    await tester.pumpAndSettle();
    expect(find.text('Ogólna'), findsOneWidget);
  });

  testWidgets('a conversation another section asks to go on with opens '
      'beside the rail in the shown section (A19 D3)', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      chatRepositoryProvider.overrideWithValue(_DietThread()),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ));
    await tester.tap(find.text('Jedzenie').first);
    await tester.pumpAndSettle();

    var closed = 0;
    final now = DateTime(2026, 12, 23, 10);
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        ConversationPageRequest(
      Conversation(
        conversationId: 'c-diet',
        sessionId: 's-diet',
        status: ConversationStatus.open,
        createdAt: now,
        lastEventAt: now,
        eventCount: 2,
        firstMessagePreview: 'zjadłem jabłko',
        subject: 'diet',
      ),
      onClosed: () => closed++,
    );
    await tester.pumpAndSettle();

    // The thread, held on the diet, beside the rail; Jedzenie stays selected.
    expect(find.byType(ConversationDetailScreen).hitTestable(), findsOneWidget);
    expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.jedzenie);
    expect(find.text('zjadłem jabłko'), findsWidgets);
    expect(find.text('Jedzenie'), findsWidgets);
    expect(find.textContaining('Zapisałem jabłko'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(DietScreen), findsOneWidget);
    expect(closed, 1);
  });

  testWidgets('a conversation of a matter\'s history opens its thread over '
      'the matter\'s page, beside the rail; Back returns to the page (A22)',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final matter = MatterSummary.fromMap(
        {'id': 'm1', 'title': 'Prezenty', 'status': 'active'});
    final container = ProviderContainer(overrides: [
      foldOpenProvider('matter-history').overrideWith((_) => true),
      chatRepositoryProvider.overrideWithValue(_MatterThread()),
      matterDetailProvider.overrideWith((ref, id) async => MatterDetail(
            matter: matter,
            links: [
              MatterLink(
                id: 'l1',
                kind: MatterLinkKind.conversation,
                targetId: 'c1',
                label: 'Co kupić na święta',
                turns: 2,
                lastAt: DateTime.utc(2026, 12, 22, 10),
                summary: const LinkSummary(
                    text: 'Wybrano książkę.', current: true),
              ),
            ],
          )),
      matterTasksProvider.overrideWith((ref, id) async => const []),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ));
    await tester.tap(find.text('Agenda').first);
    await tester.pumpAndSettle();
    activeTabContainer(container).read(pageRequestProvider.notifier).state =
        const MatterPageRequest('m1');
    await tester.pumpAndSettle();

    // The page has its chat box, a talk in the matter (A28 D7); Tab puts
    // the cursor in its field first, not into the page's buttons.
    expect(find.byKey(const Key('chat-panel')), findsOneWidget);
    expect(find.text('Rozmowa o sprawie'), findsOneWidget);
    expect(find.text('Sprawa: Prezenty'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.descendant(
        of: find.byKey(const Key('chat-panel')),
        matching: find.byWidget(focused.widget),
      ),
      findsOneWidget,
    );
    expect(focusInText(), isTrue);
    // Esc leaves the field; the page stays.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MatterPage).hitTestable(), findsOneWidget);

    await tester.tap(find.byKey(const Key('matter-story-expand-l1')));
    await tester.pumpAndSettle();
    expect(find.text('Wybrano książkę.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('matter-story-open-l1')));
    await tester.pumpAndSettle();

    // The thread, held on the matter, over the page, beside the rail.
    final thread = find.byWidgetPredicate(
        (w) => w is ConversationDetailScreen && !w.embedded);
    expect(thread.hitTestable(), findsOneWidget);
    expect(find.byType(NavigationRail).hitTestable(), findsOneWidget);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.agenda);
    expect(find.textContaining('Książka o ogrodach'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(thread, findsNothing);
    expect(find.byType(MatterPage).hitTestable(), findsOneWidget);
  });
}

/// The conversation the A22 test opens from a matter's history.
class _MatterThread implements ChatRepository {
  @override
  Future<List<Conversation>> listConversations() async => [
        Conversation(
          conversationId: 'c1',
          sessionId: 's1',
          status: ConversationStatus.open,
          createdAt: DateTime.utc(2026, 12, 22, 10),
          eventCount: 2,
          firstMessagePreview: 'Co kupić na święta',
          subject: 'matter',
          matterId: 'm1',
          matterTitle: 'Prezenty',
        ),
      ];

  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async => [
        for (final (i, (role, content)) in [
          ('user', 'Co kupić na święta?'),
          ('agent', 'Książka o ogrodach.'),
        ].indexed)
          ConversationEvent.fromMap({
            'event_id': 'e$i',
            'conversation_id': conversationId,
            'sequence': i + 1,
            'role': role,
            'content': content,
            'received_at': '2026-12-22T10:00:0${i}Z',
          }),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}

/// The turns of the diet conversation the A19 test goes on with.
class _DietThread implements ChatRepository {
  @override
  Future<List<ConversationEvent>> getEvents(String conversationId) async => [
        for (final (i, (role, content)) in [
          ('user', 'zjadłem jabłko'),
          ('agent', 'Zapisałem jabłko.'),
        ].indexed)
          ConversationEvent.fromMap({
            'event_id': 'e$i',
            'conversation_id': conversationId,
            'sequence': i + 1,
            'role': role,
            'content': content,
            'received_at': '2026-12-23T10:00:0${i}Z',
          }),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this test');
}
