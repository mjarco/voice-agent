import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/common/triage_actions.dart';

class _Port implements TriagePort {
  final letGoCalls = <(String, String)>[];

  @override
  Future<void> letGo(String id, String text) async =>
      letGoCalls.add((id, text));

  final movedCalls = <(String, String)>[];

  @override
  Future<void> moved(String id, String text) async {
    if (closed) throw TriageException('closed', closed: true);
    movedCalls.add((id, text));
  }

  _Port({this.closed = false});
  final bool closed;
  final postponed = <(String, TriageReason, String, DateTime)>[];
  int talks = 0;

  @override
  Future<List<Triage>> open() async => const [];
  @override
  Future<Triage> talk(String id) async {
    talks++;
    if (closed) throw TriageException('closed', closed: true);
    return _loose(matterId: 'm9');
  }

  @override
  Future<void> postpone(String id,
      {required TriageReason reason,
      required String text,
      required DateTime until}) async {
    postponed.add((id, reason, text, until));
  }
}

Triage _loose({String matterId = ''}) => Triage(
      id: 't1',
      subjectKind: 'task',
      subjectId: 'r1',
      title: 'Zapłacić rachunek',
      matterId: matterId,
      routineId: 'r1',
      day: '2026-12-22',
      slot: '18:00',
      picked: 'loose_task',
      stuckSince: '2026-12-10',
      open: true,
    );

Widget _host(ProviderContainer c, Triage triage) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(body: TriageButtons(triage: triage)),
      ),
    );

void main() {
  testWidgets('Porozmawiaj names the matter and opens its page with the '
      'triage\'s talk in its chat box (A34 D2)', (t) async {
    final port = _Port();
    final c = ProviderContainer(
        overrides: [deskTriagePortProvider.overrideWithValue(port)]);
    addTearDown(c.dispose);
    await t.pumpWidget(_host(c, _loose()));
    await t.tap(find.byKey(const Key('triage-talk-t1')));
    await t.pumpAndSettle();

    expect(port.talks, 1, reason: 'a loose task gets its matter first');
    final req = c.read(pageRequestProvider)! as MatterPageRequest;
    expect(req.matterId, 'm9');
    expect(req.startTalk, triageStarter);
  });

  testWidgets('a triage with a matter needs no talk call', (t) async {
    final port = _Port();
    final c = ProviderContainer(
        overrides: [deskTriagePortProvider.overrideWithValue(port)]);
    addTearDown(c.dispose);
    await t.pumpWidget(_host(c, _loose(matterId: 'm1')));
    await t.tap(find.byKey(const Key('triage-talk-t1')));
    await t.pumpAndSettle();
    expect(port.talks, 0);
    expect((c.read(pageRequestProvider)! as MatterPageRequest).matterId, 'm1');
  });

  testWidgets('a closed triage is a snackbar, nothing opens', (t) async {
    final c = ProviderContainer(overrides: [
      deskTriagePortProvider.overrideWithValue(_Port(closed: true)),
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(_host(c, _loose()));
    await t.tap(find.byKey(const Key('triage-talk-t1')));
    await t.pumpAndSettle();
    expect(find.text('Ten triaż jest już zamknięty'), findsOneWidget);
    expect(c.read(pageRequestProvider), isNull);
  });

  testWidgets('To się ruszyło asks what was done and answers with it', (t) async {
    final port = _Port();
    final c = ProviderContainer(
        overrides: [deskTriagePortProvider.overrideWithValue(port)]);
    addTearDown(c.dispose);
    await t.pumpWidget(_host(c, _loose()));
    await t.tap(find.byKey(const Key('triage-moved-t1')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('what-moved-text')), ' wysłałem ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(port.movedCalls, [('t1', 'wysłałem')]);
    expect(find.textContaining('triaż zamknięty'), findsOneWidget);
  });

  testWidgets('a sentence PA refuses stays in the dialog', (t) async {
    final c = ProviderContainer(
        overrides: [deskTriagePortProvider.overrideWithValue(_Port(closed: true))]);
    addTearDown(c.dispose);
    await t.pumpWidget(_host(c, _loose()));
    await t.tap(find.byKey(const Key('triage-moved-t1')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('what-moved-text')), 'wysłałem');
    await t.pump();
    await t.tap(find.byKey(const Key('what-moved-save')));
    await t.pumpAndSettle();
    expect(find.text('Ten triaż jest już zamknięty'), findsOneWidget);
    expect(find.text('wysłałem'), findsOneWidget);
  });

  testWidgets('an idea asks its own question and may be let go; another kind '
      'may not', (t) async {
    final port = _Port();
    final c = ProviderContainer(
        overrides: [deskTriagePortProvider.overrideWithValue(port)]);
    addTearDown(c.dispose);
    final idea = Triage.fromMap(const {
      'id': 't1',
      'subject_kind': 'task',
      'title': 'Obraz na ścianę',
      'open': true,
      'question': 'Nadal cię to ciągnie?',
      'can_let_go': true,
    });
    await t.pumpWidget(_host(c, idea));
    expect(find.textContaining('Nadal cię to ciągnie?'), findsOneWidget);
    await t.tap(find.byKey(const Key('triage-let-go-t1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Anuluj'));
    await t.pumpAndSettle();
    expect(port.letGoCalls, isEmpty, reason: 'asked first');
    await t.tap(find.byKey(const Key('triage-let-go-t1')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('let-go-text')), ' już nie ');
    await t.tap(find.byKey(const Key('let-go-send')));
    await t.pumpAndSettle();
    expect(port.letGoCalls, [('t1', 'już nie')]);
    expect(find.text('Odpuszczone: Obraz na ścianę'), findsOneWidget);

    await t.pumpWidget(_host(c, _loose()));
    expect(find.byKey(const Key('triage-let-go-t1')), findsNothing);
  });

  testWidgets('Przełóż asks why and until when, then puts it off', (t) async {
    final port = _Port();
    final c = ProviderContainer(
        overrides: [deskTriagePortProvider.overrideWithValue(port)]);
    addTearDown(c.dispose);
    await t.pumpWidget(_host(c, _loose(matterId: 'm1')));
    await t.tap(find.byKey(const Key('triage-postpone-t1')));
    await t.pumpAndSettle();

    final send = find.byKey(const Key('triage-postpone-send'));
    expect(t.widget<FilledButton>(send).onPressed, isNull);
    await t.tap(find.byKey(const Key('triage-reason-no_time')));
    await t.enterText(find.byKey(const Key('triage-postpone-text')), 'po świętach');
    await t.tap(find.byKey(const Key('triage-until-7')));
    await t.pump();
    await t.tap(send);
    await t.pumpAndSettle();

    final p = port.postponed.single;
    expect(p.$1, 't1');
    expect(p.$2, TriageReason.noTime);
    expect(p.$3, 'po świętach');
    final now = DateTime.now();
    expect(p.$4, DateTime(now.year, now.month, now.day + 7));
    expect(find.textContaining('Przełożone na'), findsOneWidget);
  });

  testWidgets('"Przełóż" is sent though its row is gone by the answer', (
    t,
  ) async {
    final port = _Port();
    final c = ProviderContainer(
      overrides: [deskTriagePortProvider.overrideWithValue(port)],
    );
    addTearDown(c.dispose);
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, on, _) =>
                  on ? TriageButtons(triage: _loose()) : const SizedBox(),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('triage-postpone-t1')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('triage-reason-${TriageReason.values.first.wire}')));
    await t.tap(find.byKey(const Key('triage-until-1')));
    shown.value = false;
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('triage-postpone-send')));
    await t.pumpAndSettle();
    expect(port.postponed, hasLength(1));
    expect(t.takeException(), isNull);
  });
}
