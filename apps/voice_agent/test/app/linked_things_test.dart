import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/diet_repository.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:pa_core/testing/fake_needs.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';
import 'package:voice_agent/core/providers/mentions_provider.dart';
import 'package:voice_agent/core/providers/needs_provider.dart';
import 'package:voice_agent/core/widgets/needs.dart';
import 'package:voice_agent/features/diet/presentation/diet_days.dart';
import 'package:voice_agent/features/diet/presentation/diet_providers.dart';
import 'package:voice_agent/features/diet/presentation/menu_screen.dart';
import 'package:voice_agent/features/files/presentation/file_screens.dart';
import 'package:voice_agent/features/files/presentation/files_providers.dart';
import 'package:voice_agent/features/matters/presentation/matter_detail_screen.dart';
import 'package:voice_agent/features/matters/presentation/matters_providers.dart';
import 'package:voice_agent/features/routines/presentation/routine_detail_screen.dart';
import 'package:voice_agent/features/routines/presentation/routines_providers.dart';

import '../features/matters/fake_matters_repository.dart';

// Needs and links on the pages that hold them (N6 of
// 2027-01/01-linked-things).

class _Diet implements DietRepository {
  final entries = [
    DietMenuEntry(
      id: 'e1',
      day: dayKey(DateTime.now()),
      slot: 'dinner',
      name: 'Bigos',
      estimate: DietEstimate.fromMap(const {'kcal': 500}),
      eaten: false,
    ),
  ];

  @override
  Future<List<DietMenuEntry>> menu(String from, String to) async =>
      List.of(entries);

  @override
  Future<void> unplan(String id) async =>
      entries.removeWhere((e) => e.id == id);

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnimplementedError('${i.memberName}');
}

const _bigos = MentionRef(MentionRef.recipe, 'b', 'Bigos');

FakeNeeds _needs(NeedSubjectKind kind, String id) => FakeNeeds([
  NeedBoard(
    subject: NeedSubject(kind: kind, id: id, name: id),
    waiting: 1,
    needs: const [
      Need(id: 'n1', text: 'kapusta', state: NeedState.proposed),
    ],
  ),
]);

Future<void> _pump(
  WidgetTester t,
  Widget page,
  List<Override> overrides, {
  MentionRef? source,
}) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        readMentionsProvider.overrideWithValue(
          () async => [
            if (source != null)
              Mention(
                source: source,
                target: _bigos,
                label: 'Bigos',
                found: const ['bigosu'],
              ),
          ],
        ),
        ...overrides,
      ],
      child: MaterialApp.router(
        routerConfig: GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => page),
            GoRoute(
              path: '/diet/own-meals/:id',
              builder: (_, s) => Scaffold(body: Text('at ${s.uri}')),
            ),
          ],
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _see(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(
    f,
    80,
    scrollable: find.byType(Scrollable).first,
  );
  await t.ensureVisible(f);
  await t.pumpAndSettle();
}

void main() {
  for (final status in [MatterStatus.active, MatterStatus.proposed]) {
    testWidgets('a matter, ${status.name}', (t) async {
      await _pump(
        t,
        const MatterDetailScreen(matterId: 'm1'),
        [
          mattersRepositoryProvider.overrideWithValue(
            FakeMattersRepository(
              details: {
                'm1': MatterDetail(
                  matter: MatterSummary(
                    id: 'm1',
                    title: 'Święta',
                    status: status,
                    nextStep: 'kupić do bigosu',
                  ),
                  timeline: const [],
                  links: const [],
                ),
              },
            ),
          ),
          needsPortProvider.overrideWithValue(
            _needs(NeedSubjectKind.matter, 'm1'),
          ),
        ],
        source: const MentionRef(MentionRef.matter, 'm1'),
      );
      if (status == MatterStatus.proposed) {
        // Nothing is bought for what is not accepted yet.
        expect(find.byKey(const Key('needs-part')), findsNothing);
      } else {
        await _see(t, find.text('kapusta'));
        expect(find.byKey(const Key('needs-buying-m1')), findsOneWidget);
      }
      await t.scrollUntilVisible(
        find.byKey(const Key('matter-field-next-step')),
        -80,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tapOnText(find.textRange.ofSubstring('bigosu'));
      await t.pumpAndSettle();
      expect(find.text('at /diet/own-meals/b'), findsOneWidget);
    });
  }

  testWidgets('a task', (t) async {
    await _pump(
      t,
      const RoutineDetailScreen(routineId: 'rtn-1'),
      [
        routinesRepositoryProvider.overrideWithValue(FakeRoutinesRepository()),
        needsPortProvider.overrideWithValue(
          _needs(NeedSubjectKind.commitment, 'rtn-1'),
        ),
      ],
      source: const MentionRef(MentionRef.commitment, 'rtn-1'),
    );
    await _see(t, find.text('kapusta'));
    expect(find.byKey(const Key('needs-buying-rtn-1')), findsOneWidget);
    await _see(t, find.text('Przepis: Bigos'));
    await t.tap(find.text('Przepis: Bigos'));
    await t.pumpAndSettle();
    expect(find.text('at /diet/own-meals/b'), findsOneWidget);
  });

  testWidgets('a planned meal: what it needs, and off the menu', (t) async {
    final diet = _Diet();
    final needs = _needs(NeedSubjectKind.meal, 'e1');
    await _pump(t, const MenuScreen(), [
      dietRepositoryProvider.overrideWithValue(diet),
      needsPortProvider.overrideWithValue(needs),
    ]);
    await t.tap(find.text('Bigos'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('need-have-n1')));
    await t.pumpAndSettle();
    expect(needs.calls, ['edit:n1:-:have:-']);
    expect(diet.entries, hasLength(1));
    // A planned meal is taken up as it is.
    expect(find.byType(SwitchListTile), findsNothing);
    await t.tap(find.byKey(const Key('menu-entry-remove')));
    await t.pumpAndSettle();
    expect(diet.entries, isEmpty);
  });

  testWidgets('a file: a link by id, and its links under it', (t) async {
    const path = 'matters/n.md';
    await _pump(
      t,
      const FileScreen(path: path),
      [
        filesRepositoryProvider.overrideWithValue(
          FakeFilesRepository(
            files: {path: 'Przepis na [bigos](pa:recipe/b)'},
          ),
        ),
      ],
      source: const MentionRef(MentionRef.file, path),
    );
    expect(find.text('Przepis: Bigos'), findsOneWidget);
    final text = t.state<EditableTextState>(find.byType(EditableText).first);
    final at = text.renderEditable.getLocalRectForCaret(
      const TextPosition(offset: 13),
    );
    await t.tapAt(text.renderEditable.localToGlobal(at.center));
    await t.pumpAndSettle();
    expect(find.text('at /diet/own-meals/b'), findsOneWidget);
  });

  testWidgets('in the sheet of a planned meal a refusal is said, and the '
      'field stays above the keyboard', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final needs = FakeNeeds([
      NeedBoard(
        subject: const NeedSubject(
          kind: NeedSubjectKind.meal,
          id: 'e1',
          name: 'Bigos',
        ),
        needs: [
          for (var i = 0; i < 8; i++)
            Need(id: 'n$i', text: 'rzecz $i', state: NeedState.proposed),
        ],
      ),
    ])..failNext = NeedsException('brak sieci');
    await _pump(t, const MenuScreen(), [
      dietRepositoryProvider.overrideWithValue(_Diet()),
      needsPortProvider.overrideWithValue(needs),
    ]);
    await t.tap(find.text('Bigos'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('need-approved-n0')));
    await t.pumpAndSettle();
    expect(find.text('Nie zapisano: brak sieci').hitTestable(), findsOneWidget);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();

    final field = find.byKey(const Key('needs-add'));
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.tap(field);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    await t.enterText(field, 'musztarda');
    await t.pumpAndSettle();
    expect(t.getRect(field).bottom, lessThanOrEqualTo(420));
  });

  testWidgets('scrolled away, the needs keep their place and what was typed', (
    t,
  ) async {
    final needs = _needs(NeedSubjectKind.matter, 'm1');
    await _pump(t, const _LongPage(), [
      needsPortProvider.overrideWithValue(needs),
    ]);
    await t.enterText(find.byKey(const Key('needs-add')), 'klucz');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    final list = find.byType(Scrollable).first;
    final position = t.state<ScrollableState>(list).position;
    position.jumpTo(3000);
    await t.pumpAndSettle();
    expect(find.text('40'), findsOneWidget);
    position.jumpTo(0);
    // At once, with no reading in between.
    await t.pump();
    expect(find.text('kapusta'), findsOneWidget);
    expect(find.text('klucz'), findsOneWidget);
  });
}

class _LongPage extends StatelessWidget {
  const _LongPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        const NeedsPart(kind: NeedSubjectKind.matter, id: 'm1'),
        for (var i = 0; i < 60; i++) SizedBox(height: 80, child: Text('$i')),
      ],
    ),
  );
}
