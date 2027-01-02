import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:voice_agent/core/providers/mentions_provider.dart';
import 'package:voice_agent/core/widgets/mention_text.dart';

const _tap = MentionRef(MentionRef.commitment, 'r1', 'Wymienić kran');
const _kitchen = MentionRef(MentionRef.matter, 'm1', 'Kuchnia');
const _note = MentionRef(MentionRef.file, 'matters/k/Plan kuchni.md');
const _item = MentionRef(MentionRef.shopping, 's1', 'lampa do Kuchni');

const _links = [
  Mention(
    source: _tap,
    target: _kitchen,
    label: 'Kuchnia',
    found: ['Kuchni'],
  ),
  Mention(source: _note, target: _kitchen, label: 'Kuchnia'),
  Mention(source: _item, target: _kitchen, label: 'Kuchnia'),
];

/// [child] at `/`; every other page shows its address.
Future<List<String>> _pump(
  WidgetTester t,
  Widget child, {
  ReadMentions? read,
}) async {
  final files = <String>[];
  Widget address(BuildContext _, GoRouterState s) =>
      Scaffold(appBar: AppBar(), body: Text('at ${s.uri}'));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        readMentionsProvider.overrideWithValue(read ?? () async => _links),
        openTreeFileProvider.overrideWithValue((_, _, path) => files.add(path)),
      ],
      child: MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => Scaffold(body: child)),
            for (final p in const ['/matter/:id', '/routine/:id', '/shopping'])
              GoRoute(path: p, builder: address),
          ],
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return files;
}

void main() {
  for (final selectable in [false, true]) {
    testWidgets('a linked word opens its thing, and Back returns '
        '(selectable: $selectable)', (t) async {
      await _pump(
        t,
        MentionText(
          'lampa do Kuchni',
          source: _tap,
          selectable: selectable,
        ),
      );
      if (selectable) {
        // tapOnText does not look into a selectable text.
        final text = t.state<EditableTextState>(find.byType(EditableText));
        final at = text.renderEditable.getLocalRectForCaret(
          const TextPosition(offset: 12),
        );
        await t.tapAt(text.renderEditable.localToGlobal(at.center));
      } else {
        await t.tapOnText(find.textRange.ofSubstring('Kuchni'));
      }
      await t.pumpAndSettle();
      expect(find.text('at /matter/m1'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.textContaining('lampa', findRichText: true), findsOneWidget);
    });
  }

  testWidgets('both directions on a page; each opens in its own way', (
    t,
  ) async {
    final files = await _pump(t, const LinksPart(thing: _kitchen));
    expect(find.text('LINKI'), findsNothing);
    expect(find.text('WSPOMNIANE W'), findsOneWidget);
    expect(find.text('Zadanie: Wymienić kran'), findsOneWidget);
    await t.tap(find.text('Plik: Plan kuchni'));
    expect(files, ['matters/k/Plan kuchni.md']);
    await t.tap(find.text('Zakupy: lampa do Kuchni'));
    await t.pumpAndSettle();
    expect(find.text('at /shopping'), findsOneWidget);
  });

  testWidgets('without links, or when they cannot be read, the text stands', (
    t,
  ) async {
    await _pump(
      t,
      const Column(
        children: [
          MentionText('lampa do Kuchni', source: _tap),
          LinksPart(thing: _tap),
        ],
      ),
      read: () async => throw Exception('offline'),
    );
    expect(find.text('lampa do Kuchni'), findsOneWidget);
    expect(find.byType(ActionChip), findsNothing);
  });
}
