import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/testing/fake_nature.dart';
import 'package:pa_core/testing/fake_openings.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/core/nature/nature_providers.dart';
import 'package:desk_agent/core/openings/openings_providers.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routine_form_screen.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/today/opened_card.dart';

const _guess = Nature(
  kind: 'deadline',
  kindLabel: 'Termin',
  kindBy: 'agent',
  importance: 'high',
  importanceLabel: 'Ważne',
  importanceBy: 'owner',
  fields: [NatureField(key: 'demanded_by', label: 'Kto wymaga?')],
  needsDate: true,
);

Future<ProviderContainer> _pump(
  WidgetTester t,
  FakeNature pa,
  Widget child, [
  List<Override> more = const [],
]) async {
  t.view.physicalSize = const Size(1200, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = ProviderContainer(
    overrides: [deskNaturePortProvider.overrideWithValue(pa), ...more],
  );
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await t.pumpAndSettle();
  return c;
}

void main() {
  const mark = NatureMark(
    subject: NatureSubject.commitment,
    id: 'r1',
    nature: _guess,
  );

  Future<void> pickKind(WidgetTester t, String kind) async {
    await t.ensureVisible(find.byKey(const Key('nature-select-kind')));
    await t.tap(find.byKey(const Key('nature-select-kind')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('nature-choice-$kind')));
    await t.pumpAndSettle();
  }

  testWidgets('a guess carries a question mark; one move confirms it', (
    t,
  ) async {
    final pa = FakeNature();
    final c = await _pump(t, pa, mark);
    expect(find.text('Termin ? · Ważne'), findsOneWidget);
    await t.tap(find.byKey(const Key('nature-r1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nature-deadline-r1')));
    await t.pumpAndSettle();
    expect(pa.calls, ['commitment r1 kind=deadline']);
    expect(c.read(progressChangesProvider), 1, reason: 'lists read again');

    await t.tap(find.byKey(const Key('nature-r1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('nature-low-r1')));
    await t.pumpAndSettle();
    expect(pa.calls.last, 'commitment r1 importance=low');
  });

  testWidgets('nothing known draws nothing', (t) async {
    final pa = FakeNature();
    await _pump(
      t,
      pa,
      const NatureMark(
        subject: NatureSubject.matter,
        id: 'm1',
        nature: null,
      ),
    );
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('a refusal is said', (t) async {
    final pa = FakeNature();
    await _pump(t, pa, mark);
    await t.tap(find.byKey(const Key('nature-r1')));
    await t.pumpAndSettle();
    pa.error = NatureException('offline');
    await t.tap(find.byKey(const Key('nature-idea-r1')));
    await t.pumpAndSettle();
    expect(find.text('Nie zapisano: offline'), findsOneWidget);
  });

  testWidgets('the page: a click on the guess, an answer with Enter and one '
      'left by the cursor', (t) async {
    final pa = FakeNature();
    await _pump(
      t,
      pa,
      const NatureSection(
        subject: NatureSubject.matter,
        id: 'm1',
        nature: _guess,
      ),
    );
    expect(find.byKey(const Key('nature-needs-date')), findsOneWidget);
    await pickKind(t, 'deadline');
    final answer = find.byKey(const Key('nature-answer-demanded_by'));
    await t.enterText(answer, 'urząd');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.enterText(answer, 'bank');
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pumpAndSettle();
    expect(pa.calls, [
      'matter m1 kind=deadline',
      'matter m1 {demanded_by: urząd}',
      'matter m1 {demanded_by: bank}',
    ]);
  });

  testWidgets('an answer goes out when the page is left', (t) async {
    final pa = FakeNature();
    await _pump(
      t,
      pa,
      const NatureSection(
        subject: NatureSubject.matter,
        id: 'm1',
        nature: _guess,
      ),
    );
    await t.enterText(
      find.byKey(const Key('nature-answer-demanded_by')),
      'urząd',
    );
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(pa.calls, ['matter m1 {demanded_by: urząd}']);
  });

  testWidgets('an older personal-agent offers no choice', (t) async {
    final pa = FakeNature()
      ..error = NatureException('Not Found', unsupported: true);
    await _pump(
      t,
      pa,
      const NatureSection(
        subject: NatureSubject.matter,
        id: 'm1',
        nature: null,
      ),
    );
    expect(find.byKey(const Key('nature-select-kind')), findsNothing);
  });

  testWidgets('a new commitment keeps what was said of it after its save', (
    t,
  ) async {
    final pa = FakeNature();
    final repo = FakeRoutinesRepository();
    await _pump(t, pa, const RoutineFormScreen(), [
      routinesRepositoryProvider.overrideWithValue(repo),
      routinesClockProvider.overrideWithValue(() => DateTime(2026, 12, 26, 10)),
    ]);
    await t.enterText(find.byKey(const Key('routine-name')), 'Kupić wkręty');
    // In the form each kind has its button (Z13).
    Future<void> pick(String kind) async {
      await t.tap(find.byKey(Key('nature-choice-$kind')));
      await t.pumpAndSettle();
    }

    await pick('errand');
    await t.enterText(
      find.byKey(const Key('nature-answer-occasion')),
      'w Castoramie',
    );
    // The same kind again, or another and back, keeps the answer.
    for (final kind in ['errand', 'idea', 'errand']) {
      await pick(kind);
    }
    expect(pa.calls, isEmpty, reason: 'nothing before the save');
    await t.tap(find.byKey(const Key('routine-save')));
    await t.pumpAndSettle();
    expect(pa.calls.single, endsWith('kind=errand {occasion: w Castoramie}'));
  });

  testWidgets('a word said on a commitment\'s page does not take the page '
      'from under the next answer', (t) async {
    final pa = FakeNature();
    final repo = FakeRoutinesRepository()
      ..detail = sampleRoutine(
        nature: const Nature(
          kind: 'deadline',
          kindBy: 'owner',
          fields: [
            NatureField(key: 'demanded_by', label: 'Kto wymaga?'),
            NatureField(key: 'missing', label: 'Czego brakuje?'),
          ],
        ),
      );
    await _pump(t, pa, const RoutineDetailScreen(routineId: 'rtn-1'), [
      routinesRepositoryProvider.overrideWithValue(repo),
      routinesClockProvider.overrideWithValue(() => DateTime(2026, 12, 26, 10)),
    ]);
    final missing = find.byKey(const Key('nature-answer-missing'));
    await t.enterText(
      find.byKey(const Key('nature-answer-demanded_by')),
      'urząd',
    );
    await t.enterText(missing, 'zaśw');
    await t.pump();
    expect(missing, findsOneWidget);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(missing).controller!.text, 'zaśw');
    expect(pa.calls.single, endsWith('{demanded_by: urząd}'));
  });

  testWidgets('Ostatnio otwierane: five at first, a gone one does not open', (
    t,
  ) async {
    final opened = <String>[];
    await _pump(
      t,
      FakeNature(),
      SingleChildScrollView(
        child: OpenedCard(firstIndex: 0, onOpen: (r) => opened.add(r.id)),
      ),
      [
        deskOpeningsPortProvider.overrideWithValue(
          FakeOpenings(
            rows: [
              const OpenedRow(
                kind: OpenedKind.file,
                id: 'docs/a.md',
                title: 'a.md',
              ),
              const OpenedRow(
                kind: OpenedKind.matter,
                id: 'm0',
                title: 'Stara',
                gone: true,
              ),
              for (var i = 1; i < 6; i++)
                OpenedRow(kind: OpenedKind.matter, id: 'm$i', title: 'S$i'),
            ],
          ),
        ),
      ],
    );
    expect(find.byKey(const Key('opened-m4')), findsNothing);
    await t.tap(find.byKey(const Key('opened-more')));
    await t.pumpAndSettle();
    for (final id in ['docs/a.md', 'm0', 'm5']) {
      await t.tap(find.byKey(Key('opened-$id')));
    }
    expect(opened, ['docs/a.md', 'm5']);
  });

  testWidgets('an answer refused goes out again unchanged', (t) async {
    final pa = FakeNature();
    await _pump(t, pa, const NatureSection(
        subject: NatureSubject.matter,
        id: 'm1',
        nature: _guess,
      ));
    final answer = find.byKey(const Key('nature-answer-demanded_by'));
    pa.error = NatureException('offline');
    await t.enterText(answer, 'urząd');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(pa.calls, isEmpty);
    pa.error = null;
    await t.enterText(answer, 'urząd');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(pa.calls, ['matter m1 {demanded_by: urząd}']);
  });

  testWidgets('the choice comes when PA can be reached again', (t) async {
    final pa = FakeNature()
      ..error = NatureException('offline', unreachable: true);
    await _pump(t, pa, const NatureSection(
        subject: NatureSubject.matter,
        id: 'm1',
        nature: _guess,
      ));
    expect(find.byKey(const Key('nature-select-kind')), findsNothing);
    pa.error = null;
    await t.pump(const Duration(seconds: 31));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('nature-select-kind')), findsOneWidget);
    expect(pa.asked, 2);
  });

  testWidgets('in a form the cursor stays inside the word', (t) async {
    final pa = FakeNature();
    var nature = _guess;
    await _pump(
      t,
      pa,
      StatefulBuilder(
        builder: (_, setState) => NatureEditor(
          inForm: true,
          words: natureWordsForTests,
          nature: nature,
          onKind: (_) {},
          onImportance: (_) {},
          onAnswer: (key, text) async {
            setState(
              () => nature = Nature(
                kind: 'deadline',
                fields: [NatureField(key: key, label: 'Kto?', value: text)],
              ),
            );
            return true;
          },
        ),
      ),
    );
    await t.showKeyboard(find.byKey(const Key('nature-answer-demanded_by')));
    t.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'abcd',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await t.pumpAndSettle();
    final field = t.widget<TextField>(
      find.byKey(const Key('nature-answer-demanded_by')),
    );
    expect(field.controller!.selection.baseOffset, 2);
  });
}
