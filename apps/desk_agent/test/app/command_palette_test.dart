import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:pa_core/core/words/fuzzy_search.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/app/command_palette.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/recipes_screen.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/today/today_screen.dart';
import 'package:desk_agent/main.dart';

import '../features/diet/fake_diet_repository.dart';
import 'keys.dart';

/// The command palette, ⌘K (A32).

Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  List<Override> more = const [],
}) async {
  tester.view.physicalSize = const Size(1180, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      ...more,
      mattersProvider.overrideWith(
        (ref) async => (
          proposed: const <MatterSummary>[],
          matters: const [
            MatterSummary(id: 'm1', title: 'Remont łazienki'),
            MatterSummary(
              id: 'm2',
              title: 'Kafelki',
              parentId: 'm1',
              path: [MatterRef(id: 'm1', title: 'Remont łazienki')],
            ),
          ],
        ),
      ),
      ownMealsProvider.overrideWith(
        (ref) async => [sampleOwnMeal(id: 'om9', name: 'Leczo')],
      ),
      conversationsProvider.overrideWith(
        (ref) async => [
          Conversation.fromMap({
            'conversation_id': 'c1',
            'session_id': 's1',
            'status': 'open',
            'created_at': '2026-12-23T09:00:00Z',
            'event_count': 2,
            'subject': 'day',
            'first_message_preview': 'Prezent dla mamy',
          }),
        ],
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> openPage(WidgetTester tester, Widget page) async {
  Navigator.of(
    tester.element(find.byType(TodayScreen)),
  ).push(MaterialPageRoute<void>(builder: (_) => page));
  await tester.pumpAndSettle();
}

Future<void> palette(WidgetTester t, String query) async {
  await press(t, LogicalKeyboardKey.keyK, meta: true);
  expect(find.byKey(const Key('command-palette')), findsOneWidget);
  await t.enterText(find.byKey(const Key('command-palette-field')), query);
  await t.pumpAndSettle();
}

List<String> shownLabels(WidgetTester t) => [
      for (final row in t.widgetList<SignalRow>(find.descendant(
        of: find.byKey(const Key('command-palette')),
        matching: find.byType(SignalRow),
      )))
        row.title,
    ];

void main() {
  group('the search', () {
    PaletteEntry e(String label) => PaletteEntry(label, 'x', () {});

    test('Polish letters and case are folded', () {
      expect(foldForSearch('Dziś ŻÓŁĆ'), 'dzis zolc');
      expect(filterPalette([e('Dziś'), e('Zakupy')], 'dzis').single.label,
          'Dziś');
    });

    test('every word must be there; a label that starts with the first word '
        'comes first', () {
      final shown = filterPalette(
        [e('Nowa rutyna'), e('Rutyny'), e('Rozmowa o rutynie')],
        'ruty',
      );
      expect(shown.map((x) => x.label), ['Rutyny', 'Nowa rutyna',
          'Rozmowa o rutynie']);
      expect(filterPalette([e('Nowa rutyna'), e('Rutyny')], 'ruty now')
          .map((x) => x.label), ['Nowa rutyna']);
    });
  });

  test('groups stand by their best hit, a key is no part of the group', () {
    PaletteEntry e(String label, String kind) => PaletteEntry(label, kind, () {});
    final all = [
      e('Nowa', 'Tutaj · ⌘N'),
      e('Remont', 'Sprawa'),
      e('Odśwież', 'Tutaj'),
    ];
    expect(groupPalette(all).map((x) => x.label), ['Nowa', 'Odśwież', 'Remont']);
    expect(all.first.keys, '⌘N');
  });

  testWidgets('↓ keeps the highlighted row in view, across the headings', (
    t,
  ) async {
    await pumpApp(t);
    await palette(t, '');
    final list = find.descendant(
      of: find.byKey(const Key('command-palette')),
      matching: find.byType(ListView),
    );
    for (var i = 1; i <= 12; i++) {
      await press(t, LogicalKeyboardKey.arrowDown);
      final row = t.getRect(find.byKey(Key('palette-$i')));
      final view = t.getRect(list);
      expect(row.top, greaterThanOrEqualTo(view.top - .5));
      expect(row.bottom, lessThanOrEqualTo(view.bottom + .5));
    }
  });

  testWidgets('the buttons of a box beside a list are not offered', (t) async {
    await pumpApp(t);
    await openPage(
      t,
      Scaffold(
        body: Column(
          children: [
            TextButton(onPressed: () {}, child: const Text('Strony')),
            Card(
              key: const Key('talk-beside'),
              child: TextButton(onPressed: () {}, child: const Text('Dodaj')),
            ),
          ],
        ),
      ),
    );
    await palette(t, '');
    expect(shownLabels(t), contains('Strony'));
    expect(shownLabels(t), isNot(contains('Dodaj')));
  });

  testWidgets('a section by name: Enter switches to it', (t) async {
    final container = await pumpApp(t);
    await palette(t, 'zaku');
    expect(shownLabels(t).first, 'Zakupy');
    await press(t, LogicalKeyboardKey.enter);
    expect(find.byKey(const Key('command-palette')), findsNothing);
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.zakupy);
  });

  testWidgets("the view's ⌘N by its name and its buttons, not the rows' "
      'buttons; ↓ Enter presses the highlighted one', (t) async {
    await pumpApp(t);
    final pressed = <String>[];
    await openPage(
      t,
      ShortcutScope(
        onNew: () => pressed.add('new'),
        newLabel: 'Nowa rutyna',
        child: Scaffold(
          appBar: AppBar(
            actions: [
              TextButton(
                onPressed: () => pressed.add('kalendarze'),
                child: const Text('Kalendarze'),
              ),
              TextButton(
                onPressed: () => pressed.add('rutyny'),
                child: const Text('Rutyny'),
              ),
            ],
          ),
          body: KeyRow(
            index: 0,
            id: 'r1',
            child: TextButton(
              onPressed: () => pressed.add('row'),
              child: const Text('Zrobione'),
            ),
          ),
        ),
      ),
    );
    await palette(t, '');
    final all = shownLabels(t);
    // The view's ⌘N first, then its buttons (the bar's Back among them).
    expect(all.first, 'Nowa rutyna');
    expect(all.take(4), containsAll(['Wstecz', 'Kalendarze', 'Rutyny']));
    expect(all, isNot(contains('Zrobione')));

    await t.enterText(find.byKey(const Key('command-palette-field')), 'rut');
    await t.pumpAndSettle();
    expect(shownLabels(t).take(2), ['Rutyny', 'Nowa rutyna']);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.enter);
    expect(pressed, ['new']);
  });

  testWidgets('a recipe opens its page in Jedzenie; a mini matter shows its '
      'path', (t) async {
    final container = await pumpApp(t);
    await palette(t, 'kafel');
    expect(shownLabels(t), ['Kafelki — Remont łazienki']);
    await t.enterText(find.byKey(const Key('command-palette-field')), 'lecz');
    await t.pumpAndSettle();
    expect(shownLabels(t), ['Leczo']);
    await press(t, LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.byType(RecipeScreen), findsOneWidget);
    // In Jedzenie, whatever section the palette was opened over.
    expect(activeTabContainer(container).read(selectedSectionProvider), DeskSection.jedzenie);
  });

  testWidgets('a conversation by its first message', (t) async {
    await pumpApp(t);
    await palette(t, 'prezent');
    expect(shownLabels(t), ['Prezent dla mamy']);
  });

  group('what @ offers', () {
    TreeFile file(String path) => (
      path: path,
      entry: FileEntry(name: baseTreeName(path), isDir: false),
    );
    final offers = [
      mentionTargetsProvider.overrideWith(
        (ref) async => const [
          MentionRef(MentionRef.matter, 'm1', 'Remont łazienki'),
          MentionRef(MentionRef.matter, 'm2', 'Kafelki'),
          MentionRef(MentionRef.commitment, 'r1', 'Zamówić kafelki'),
          MentionRef(MentionRef.recipe, 'om9', 'Leczo'),
        ],
      ),
      matterFilesProvider.overrideWith(
        (ref) async => [
          file('matters/remont/Wycena kafelków.md'),
          file('matters/remont/Plan.md'),
        ],
      ),
    ];

    testWidgets('everything is found by ⌘K too, each thing once', (t) async {
      final container = await pumpApp(t, more: offers);
      await palette(t, 'kafelk');
      expect(shownLabels(t), [
        'Kafelki — Remont łazienki',
        'Zamówić kafelki',
        'Wycena kafelków',
      ]);
      for (final o in container.read(mentionOffersProvider)!) {
        await t.enterText(
          find.byKey(const Key('command-palette-field')),
          o.name,
        );
        await t.pumpAndSettle();
        expect(
          shownLabels(t).where((l) => l.startsWith(o.name)),
          hasLength(1),
          reason: o.name,
        );
      }
    });

    testWidgets('letters in order find it, as after @', (t) async {
      await pumpApp(t, more: offers);
      await palette(t, 'rmnt');
      expect(shownLabels(t), contains('Remont łazienki'));
    });

    for (final (query, kind) in [
      ('zamowic', RoutinePageRequest),
      ('wycena', FilePageRequest),
    ]) {
      testWidgets('Enter opens it: $kind', (t) async {
        final container = await pumpApp(t, more: offers);
        final asked = <PageRequest?>[];
        activeTabContainer(container).listen(
          pageRequestProvider,
          (_, r) => asked.add(r),
        );
        await palette(t, query);
        await press(t, LogicalKeyboardKey.enter);
        expect(asked.whereType<PageRequest>().single.runtimeType, kind);
      });
    }
  });

  test('scattered letters count only when no name holds the word', () {
    expect(findBest(['karta na', 'kran'], 'kran', (s) => s), ['kran']);
    expect(findBest(['karta na'], 'krna', (s) => s), ['karta na']);
    expect(findBest(['b', 'a'], ' ', (s) => s), ['b', 'a']);
  });
}
