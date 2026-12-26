import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/testing/fake_nature.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/widgets/nature.dart';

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
  Widget child,
) async {
  final c = ProviderContainer(
    overrides: [naturePortProvider.overrideWithValue(pa)],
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
    title: 'Wniosek',
    nature: _guess,
  );
  const section = NatureSection(
    subject: NatureSubject.matter,
    id: 'm1',
    nature: _guess,
  );

  testWidgets('a tap on the mark confirms the guess in its sheet, which shows '
      'it at once', (t) async {
    final pa = FakeNature();
    final c = await _pump(t, pa, mark);
    expect(find.text('Termin ? · Ważne'), findsOneWidget);
    await t.tap(find.byKey(const Key('nature-r1')));
    await t.pumpAndSettle();
    expect(find.text('Wniosek'), findsOneWidget);
    final deadline = find.byKey(const Key('nature-choice-deadline'));
    expect(t.widget<ChoiceChip>(deadline).selected, isFalse);
    await t.tap(deadline);
    await t.pumpAndSettle();
    expect(pa.calls, ['commitment r1 kind=deadline']);
    expect(t.widget<ChoiceChip>(deadline).selected, isTrue);
    expect(c.read(progressChangesProvider), 1);
    expect(c.read(agendaChangesProvider), 1);
  });

  testWidgets('an answer typed goes out when the sheet is swept away', (
    t,
  ) async {
    final pa = FakeNature();
    await _pump(t, pa, mark);
    await t.tap(find.byKey(const Key('nature-r1')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const Key('nature-answer-demanded_by')),
      'urząd',
    );
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(pa.calls, ['commitment r1 {demanded_by: urząd}']);
  });

  testWidgets('a refusal is said and changes nothing', (t) async {
    final pa = FakeNature();
    await _pump(t, pa, section);
    pa.error = NatureException('offline');
    await t.tap(find.byKey(const Key('nature-choice-idea')));
    await t.pumpAndSettle();
    expect(find.text('Nie zapisano: offline'), findsOneWidget);
    expect(
      t
          .widget<ChoiceChip>(find.byKey(const Key('nature-choice-idea')))
          .selected,
      isFalse,
    );
  });

  testWidgets('an older personal-agent offers no choice', (t) async {
    await _pump(
      t,
      FakeNature()..error = NatureException('x', unsupported: true),
      section,
    );
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('a deadline is red, another late thing orange, an idea neither', (
    t,
  ) async {
    late BuildContext context;
    await _pump(
      t,
      FakeNature(),
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    final red = Theme.of(context).colorScheme.error;
    expect(lateColor(context, Lateness.red), red);
    expect(lateColor(context, Lateness.orange), isNot(red));
    expect(
      lateColor(context, Lateness.plain),
      lateColor(context, Lateness.orange),
    );
    expect(lateColor(context, Lateness.none), isNull);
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
    expect(find.byType(ChoiceChip), findsNothing);
    pa.error = null;
    await t.pump(const Duration(seconds: 31));
    await t.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsWidgets);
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

  testWidgets('a refusal in the sheet is said in the sheet', (t) async {
    final pa = FakeNature();
    await _pump(t, pa, mark);
    await t.tap(find.byKey(const Key('nature-r1')));
    await t.pumpAndSettle();
    pa.error = NatureException('offline');
    await t.tap(find.byKey(const Key('nature-choice-idea')));
    await t.pumpAndSettle();
    expect(
      find.byKey(const Key('nature-refused')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
  });
}
