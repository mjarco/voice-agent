import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/testing/fake_progress.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/widgets/progress.dart';

/// The recording feature's button, reduced to its contract: a tap (or an
/// open by the microphone) gives the words.
/// A long press says that words are on their way.
Widget _dictation({
  required ValueChanged<String> onText,
  bool start = false,
  ValueChanged<bool>? onBusy,
}) => TextButton(
  onPressed: () => onText('odebrałem klucze'),
  onLongPress: () => onBusy?.call(true),
  child: Text(start ? 'Słucham' : 'Powiedz'),
);

/// Answers a sentence only when told to.
class _Slow extends FakeProgress {
  final gate = Completer<void>();
  @override
  Future<ProgressEntry?> sayOnCommitment(String routineId, String text) async {
    await gate.future;
    return super.sayOnCommitment(routineId, text);
  }
}

Future<ProviderContainer> _pump(WidgetTester t, FakeProgress port,
    {bool speech = true}) async {
  final c = ProviderContainer(overrides: [
    progressPortProvider.overrideWithValue(port),
    if (speech) dictationButtonProvider.overrideWithValue(_dictation),
  ]);
  addTearDown(c.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CommitmentProgress(routineId: 'r1', title: 'Klucze'),
        ),
      ),
    ),
  ));
  await t.pumpAndSettle();
  return c;
}

void main() {
  testWidgets('a typed sentence is kept, listed and taken back', (t) async {
    final port = FakeProgress();
    final c = await _pump(t, port);
    await t.tap(find.byKey(const Key('progress-field')));
    await t.pumpAndSettle();
    expect(find.text('Klucze'), findsOneWidget);
    await t.enterText(find.byKey(const Key('what-moved-text')), ' umówiłem się ');
    await t.pump();
    await t.tap(find.byKey(const Key('what-moved-save')));
    await t.pumpAndSettle();
    expect(port.calls, ['commitment r1: umówiłem się']);
    expect(find.byKey(const Key('progress-p1')), findsOneWidget);
    // A screen reader reads the field and the sentence apart.
    expect(
      t.getSemantics(find.byKey(const Key('progress-field'))).label,
      whatMoved,
    );
    expect(c.read(progressChangesProvider), 1);
    await t.tap(find.text('Cofnij'));
    await t.pumpAndSettle();
    expect(port.calls.last, 'undo commitment r1 p1');
    expect(find.byKey(const Key('progress-p1')), findsNothing);
  });

  testWidgets('spoken words go after the typed ones and wait for Zapisz',
      (t) async {
    final port = FakeProgress();
    await _pump(t, port);
    await t.tap(find.byKey(const Key('progress-speak')));
    await t.pumpAndSettle();
    expect(find.text('Słucham'), findsOneWidget);
    await t.enterText(find.byKey(const Key('what-moved-text')), 'Wczoraj');
    await t.tap(find.text('Słucham'));
    await t.pump();
    expect(find.text('Wczoraj odebrałem klucze'), findsOneWidget);
    expect(port.calls, isEmpty);
    await t.tap(find.byKey(const Key('what-moved-save')));
    await t.pumpAndSettle();
    expect(port.calls, ['commitment r1: Wczoraj odebrałem klucze']);
  });

  testWidgets('a sentence that was not kept stays in the sheet', (t) async {
    final port = FakeProgress();
    await _pump(t, port);
    await t.tap(find.byKey(const Key('progress-field')));
    await t.pumpAndSettle();
    port.error = ProgressException('offline');
    await t.enterText(find.byKey(const Key('what-moved-text')), 'zrobione');
    await t.pump();
    await t.tap(find.byKey(const Key('what-moved-save')));
    await t.pumpAndSettle();
    expect(find.text('Nie zapisano: offline'), findsOneWidget);
    expect(find.text('zrobione'), findsOneWidget);
  });

  testWidgets('on a triage\'s own commitment it closes the triage', (t) async {
    await _pump(t, FakeProgress()..triageRoutines = {'r1'});
    await t.tap(find.byKey(const Key('progress-field')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('what-moved-text')), 'wysłane');
    await t.pump();
    await t.tap(find.byKey(const Key('what-moved-save')));
    await t.pumpAndSettle();
    expect(find.text('Zapisane, triaż zamknięty'), findsOneWidget);
    expect(find.text('Cofnij'), findsNothing);
  });

  testWidgets('an older personal-agent shows no field; without speech no mic',
      (t) async {
    await _pump(t, FakeProgress()..error = ProgressException('x', unsupported: true));
    expect(find.byKey(const Key('progress-field')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _pump(t, FakeProgress(), speech: false);
    expect(find.byKey(const Key('progress-field')), findsOneWidget);
    expect(find.byKey(const Key('progress-speak')), findsNothing);
  });

  testWidgets('Zapisz waits for the words on their way', (t) async {
    final port = FakeProgress();
    await _pump(t, port);
    await t.tap(find.byKey(const Key('progress-field')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('what-moved-text')), 'Wczoraj');
    await t.longPress(find.text('Powiedz'));
    await t.pump();
    await t.tap(find.byKey(const Key('what-moved-save')));
    await t.pump();
    expect(port.calls, isEmpty);
  });

  for (final refused in [false, true]) {
    testWidgets('pulled down while PA answers (refused: $refused), the sheet '
        'still tells how it went', (t) async {
      final port = _Slow();
      final c = await _pump(t, port);
      await t.tap(find.byKey(const Key('progress-field')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('what-moved-text')), 'zrobione');
      await t.pump();
      await t.tap(find.byKey(const Key('what-moved-save')));
      await t.pump();
      await t.fling(find.text('Klucze'), const Offset(0, 600), 2000);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('what-moved-text')), findsNothing);
      if (refused) port.error = ProgressException('offline');
      port.gate.complete();
      await t.pumpAndSettle();
      if (refused) {
        expect(find.text('Nie zapisano: offline: „zrobione”'), findsOneWidget);
      } else {
        expect(find.text('Cofnij'), findsOneWidget);
        expect(c.read(progressChangesProvider), 1);
      }
      expect(find.byType(CommitmentProgress), findsOneWidget);
    });
  }
}
