import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/mention.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/common/mention_text.dart';
import 'package:desk_agent/features/common/mentionable.dart';

const _offers = [
  MentionRef(MentionRef.matter, 'm1', 'Kuchnia'),
  MentionRef(MentionRef.recipe, 'r1', 'Bigos'),
  MentionRef(MentionRef.commitment, 'k1', 'Kupić kran'),
];

/// What the form heard of the field.
final heard = <String>[];

Future<(ProviderContainer, TextEditingController, List<String>)> _field(
  WidgetTester t, {
  List<MentionRef>? offers = _offers,
  String Function(MentionRef)? insert,
}) async {
  final c = TextEditingController();
  final sent = <String>[];
  heard.clear();
  final container = ProviderContainer(
    overrides: [mentionOffersProvider.overrideWithValue(offers)],
  );
  addTearDown(container.dispose);
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Mentionable(
            controller: c,
            insert: insert,
            child: TextField(
              controller: c,
              autofocus: true,
              onSubmitted: sent.add,
              onChanged: heard.add,
              onEditingComplete: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await t.pump();
  return (container, c, sent);
}

Future<void> _type(WidgetTester t, String text) async {
  await t.enterText(find.byType(TextField), text);
  await t.pumpAndSettle();
}

final _menu = find.byKey(const Key('mention-menu'));

void main() {
  testWidgets('@ offers, typing narrows, Enter puts the name in', (t) async {
    final (container, c, _) = await _field(t);
    await _type(t, 'Blat, @');
    expect(find.text('Kuchnia'), findsOneWidget);
    expect(find.text('Bigos'), findsOneWidget);
    await _type(t, 'Blat, @kuch');
    expect(find.text('Bigos'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect((c.text, heard.last), ('Blat, Kuchnia ', 'Blat, Kuchnia '));
    expect(c.selection.baseOffset, c.text.length);
    expect(_menu, findsNothing);
    final kept = container.read(pickedMentionsProvider).take(['Blat, Kuchnia']);
    expect(kept.single.target, _offers[0]);
  });

  testWidgets('↓ chooses, a click picks, Esc leaves the @', (t) async {
    final (_, c, _) = await _field(t);
    await _type(t, '@');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(c.text, 'Bigos ');

    await _type(t, 'x @ku');
    await t.tap(find.byKey(const Key('mention-commitment-k1')));
    await t.pumpAndSettle();
    expect(c.text, 'x Kupić kran ');

    await _type(t, 'x @k');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect((c.text, _menu.evaluate().length), ('x @k', 0));
    await _type(t, 'x @ku');
    expect(_menu, findsNothing);
  });

  testWidgets('no menu in an address, without a hit, or from an older '
      'personal-agent', (t) async {
    await _field(t);
    await _type(t, 'jan@kuchnia.pl');
    expect(_menu, findsNothing);
    await _type(t, '@zzz');
    expect(_menu, findsNothing);
    await _field(t, offers: null);
    await _type(t, '@');
    expect(_menu, findsNothing);
  });

  testWidgets('the list stands at the @, also in a page beside panels', (
    t,
  ) async {
    final c = TextEditingController();
    addTearDown(c.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [mentionOffersProvider.overrideWithValue(_offers)],
        child: MaterialApp(
          home: Row(
            children: [
              const SizedBox(width: 300),
              Expanded(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: Mentionable(
                        controller: c,
                        child: TextField(controller: c, autofocus: true),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await _type(t, '@');
    expect(t.getTopLeft(_menu).dx, closeTo(308, 2));
    await _type(t, '${'długi tekst ' * 3}@');
    expect(t.getTopRight(_menu).dx, lessThanOrEqualTo(800));
  });

  testWidgets('⌘ and Shift with Enter stay with the form', (t) async {
    final (_, c, _) = await _field(t);
    await _type(t, '@ku');
    for (final k in [
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.shiftLeft,
    ]) {
      await t.sendKeyDownEvent(k);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(k);
      expect(c.text, startsWith('@ku'));
    }
  });

  testWidgets('in a file the link is written out', (t) async {
    final (container, c, _) = await _field(t, insert: (r) => '[${r.name}](x)');
    await _type(t, '@big');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(c.text, '[Bigos](x) ');
    expect(container.read(pickedMentionsProvider).isEmpty, isTrue);
  });

  testWidgets('the words of a link open it; the page tells both ways', (
    t,
  ) async {
    const task = MentionRef(MentionRef.commitment, 'k1', 'Kran');
    const note = MentionRef(MentionRef.file, 'matters/a/plan.md', 'plan.md');
    final container = ProviderContainer(
      overrides: [
        mentionsProvider.overrideWith(
          (ref) async => [
            Mention(
              source: task,
              target: _offers[0],
              label: 'Kuchnia',
              found: const ['Kuchni'],
            ),
            const Mention(source: note, target: task, label: 'Kran'),
            const Mention(source: note, target: task, label: 'kran'),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                MentionText('Kran do Kuchni', source: task),
                LinksPart(thing: task),
                LinksPart(thing: MentionRef(MentionRef.recipe, 'none')),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Linki'), findsOneWidget);
    expect(find.text('Sprawa: Kuchnia'), findsOneWidget);
    expect(find.text('Wspomniane w'), findsOneWidget);
    expect(find.text('Plik: plan'), findsOneWidget);

    await t.tapOnText(find.textRange.ofSubstring('Kuchni').first);
    final asked = container.read(pageRequestProvider);
    expect(asked, isA<MatterPageRequest>());
    expect((asked! as MatterPageRequest).matterId, 'm1');
  });

  testWidgets('a row drawn anew under a pressed mouse still opens the link', (
    t,
  ) async {
    const item = MentionRef(MentionRef.shopping, 's1');
    final container = ProviderContainer(
      overrides: [
        mentionsProvider.overrideWith(
          (ref) async => [
            Mention(
              source: item,
              target: _offers[0],
              label: 'Kuchnia',
              found: const ['Kuchnia'],
            ),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    var opened = 0;
    late StateSetter redraw;
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) {
                redraw = set;
                return InkWell(
                  onTap: () => opened++,
                  // Not const: a new one with each drawing, as in a list.
                  // ignore: prefer_const_constructors
                  child: MentionText('Kuchnia', source: item),
                );
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final press = await t.startGesture(t.getCenter(find.byType(MentionText)));
    redraw(() {});
    await t.pump();
    await press.up();
    await t.pumpAndSettle();
    expect(container.read(pageRequestProvider), isA<MatterPageRequest>());
    expect(opened, 0);
  });
}
