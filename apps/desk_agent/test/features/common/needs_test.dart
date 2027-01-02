import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/words/need_words.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/testing/fake_needs.dart';

import 'package:desk_agent/core/needs_provider.dart';
import 'package:desk_agent/features/common/needs.dart';

const _tap = NeedSubject(
  kind: NeedSubjectKind.commitment,
  id: 't1',
  name: 'Wymiana kranu',
);

NeedBoard _board({
  List<Need> needs = const [],
  bool ready = false,
  String? byMatter,
  NeedSubject subject = _tap,
}) => NeedBoard(
  subject: subject,
  ready: ready,
  buying: byMatter != null,
  buyingMatterId: byMatter,
  waiting: needs.where((n) => n.state == NeedState.proposed).length,
  needs: needs,
);

Future<void> _show(
  WidgetTester t,
  FakeNeeds port, {
  NeedSubject subject = _tap,
  bool live = true,
}) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [deskNeedsPortProvider.overrideWithValue(port)],
      child: MaterialApp(
        home: Scaffold(
          body: NeedsPart(kind: subject.kind, id: subject.id, live: live),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a thing typed with Enter is approved and waits in the '
      'background until the switch is on', (t) async {
    final port = FakeNeeds([_board()]);
    await _show(t, port);
    await t.enterText(find.byKey(const Key('needs-add')), ' bateria ');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(port.calls, ['add:t1:bateria:-']);
    expect(find.text('bateria'), findsOneWidget);
    expect(find.text('w tle'), findsOneWidget);
    expect(find.text('Potrzebne · do kupienia 1'), findsOneWidget);

    await t.tap(find.byKey(const Key('needs-buying-t1')));
    await t.pumpAndSettle();
    expect(port.calls.last, 'buying:t1:true');
    expect(find.text('na liście'), findsOneWidget);
  });

  testWidgets('a proposal is answered: Kup, Mam, Niepotrzebne', (t) async {
    final port = FakeNeeds([
      _board(
        needs: const [
          Need(id: 'a', text: 'kran', state: NeedState.proposed),
          Need(id: 'b', text: 'klucz', state: NeedState.proposed),
          Need(id: 'c', text: 'wiadro', state: NeedState.proposed),
        ],
      ),
    ]);
    await _show(t, port);
    expect(find.text('Potrzebne · do odpowiedzi 3'), findsOneWidget);
    await t.tap(find.byKey(const Key('need-approved-a')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('need-have-b')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('need-unneeded-c')));
    await t.pumpAndSettle();
    expect(port.calls, [
      'edit:a:-:approved:-',
      'edit:b:-:have:-',
      'edit:c:-:unneeded:-',
    ]);
    expect(find.text('masz'), findsOneWidget);
    // Turned down: folded away, and it may be taken back.
    expect(find.text('wiadro'), findsNothing);
    await t.tap(find.text('Niepotrzebne (1)'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('need-menu-c')));
    await t.pumpAndSettle();
    await t.tap(find.text('Jednak kup'));
    await t.pumpAndSettle();
    expect(port.calls.last, 'edit:c:-:approved:-');
  });

  testWidgets('a meal has no switch, and its offered ingredient is answered '
      'by its text', (t) async {
    const meal = NeedSubject(
      kind: NeedSubjectKind.meal,
      id: 'm1',
      name: 'Pierogi',
    );
    final port = FakeNeeds([
      _board(
        subject: meal,
        needs: const [Need(id: '', text: 'mąka', state: NeedState.proposed)],
      ),
    ]);
    await _show(t, port, subject: meal);
    expect(find.text('Kupuję do tego'), findsNothing);
    await t.tap(find.byKey(const Key('need-approved-mąka')));
    await t.pumpAndSettle();
    expect(port.calls, ['add:m1:mąka:approved']);
  });

  testWidgets('one thing goes on the list by hand, and back', (t) async {
    final port = FakeNeeds([
      _board(
        needs: const [
          Need(
            id: 'a',
            text: 'kran',
            state: NeedState.approved,
            place: NeedPlace.background,
          ),
        ],
      ),
    ]);
    await _show(t, port);
    await t.tap(find.byKey(const Key('need-menu-a')));
    await t.pumpAndSettle();
    await t.tap(find.text('Na listę już teraz'));
    await t.pumpAndSettle();
    expect(find.text('na liście'), findsOneWidget);
    await t.tap(find.byKey(const Key('need-menu-a')));
    await t.pumpAndSettle();
    await t.tap(find.text('Z powrotem w tło'));
    await t.pumpAndSettle();
    expect(port.calls, ['edit:a:-:-:true', 'edit:a:-:-:false']);
    expect(find.text('w tle'), findsOneWidget);
  });

  testWidgets('taken up with its matter: the switch is on and not its own', (
    t,
  ) async {
    await _show(t, FakeNeeds([_board(byMatter: 'm9')]));
    expect(find.text('Włączone dla całej sprawy'), findsOneWidget);
    final tile = t.widget<SwitchListTile>(
      find.byKey(const Key('needs-buying-t1')),
    );
    expect(tile.value, isTrue);
    expect(tile.onChanged, isNull);
  });

  testWidgets('everything is there: it says so', (t) async {
    await _show(
      t,
      FakeNeeds([
        _board(
          ready: true,
          needs: const [Need(id: 'a', text: 'kran', state: NeedState.have)],
        ),
      ]),
    );
    expect(find.text('Potrzebne · masz już wszystko'), findsOneWidget);
  });

  testWidgets('a refused save says why and keeps the text', (t) async {
    final port = FakeNeeds([_board()])..failNext = NeedsException('za długie');
    await _show(t, port);
    await t.enterText(find.byKey(const Key('needs-add')), 'kran');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Nie zapisano: za długie'), findsOneWidget);
    expect(
      t.widget<TextField>(find.byKey(const Key('needs-add'))).controller!.text,
      'kran',
    );
  });

  testWidgets('nothing from an older personal-agent, a retry after a failed '
      'read', (t) async {
    final port = FakeNeeds([_board()])
      ..error = NeedsException('404', unsupported: true);
    await _show(t, port);
    expect(find.byKey(const Key('needs-title')), findsNothing);
    expect(find.byKey(const Key('needs-retry')), findsNothing);

    final down = FakeNeeds([_board()])..error = NeedsException('nie ma sieci');
    await t.pumpWidget(const SizedBox());
    await _show(t, down);
    down.error = null;
    await t.tap(find.byKey(const Key('needs-retry')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('needs-title')), findsOneWidget);
  });

  testWidgets('one that is over shows what it needed, without answers', (
    t,
  ) async {
    await _show(
      t,
      FakeNeeds([
        _board(
          needs: const [Need(id: 'a', text: 'kran', state: NeedState.proposed)],
        ),
      ]),
      live: false,
    );
    expect(find.text('kran'), findsOneWidget);
    expect(find.text('Kup'), findsNothing);
    expect(find.byKey(const Key('needs-add')), findsNothing);
  });

  Need home(HomeAnswer answer, {bool doubt = false, String? boughtFor}) => Need(
    id: 'a',
    text: 'kran',
    state: NeedState.proposed,
    home: NeedHome(
      answer: answer,
      thing: 'bateria',
      since: DateTime(2026, 11, 5),
      doubt: doubt,
      boughtFor: boughtFor,
      days: 30,
    ),
  );

  test('the line of what is at home', () {
    String line(NeedHome h) =>
        homeLine(Need(id: 'a', text: 'Kran', state: NeedState.proposed), h);
    final at = DateTime(2026, 12, 28);
    for (final (h, want) in [
      (
        NeedHome(answer: HomeAnswer.have, thing: 'kran', since: at),
        'masz: kupione 28 grudnia',
      ),
      (
        NeedHome(answer: HomeAnswer.have, thing: 'kran', since: at, said: true),
        'masz: mówisz, że jest, od 28 grudnia',
      ),
      (
        NeedHome(
          answer: HomeAnswer.maybe,
          thing: 'bateria',
          since: at,
          boughtFor: 'Łazienka',
        ),
        'może masz: bateria, kupione 28 grudnia, do: Łazienka',
      ),
      (
        NeedHome(answer: HomeAnswer.gone, thing: 'kran', since: at),
        'brak: ostatnio kupione 28 grudnia',
      ),
      (const NeedHome(answer: HomeAnswer.gone, thing: 'kran'), 'brak'),
    ]) {
      expect(line(h), want);
    }
  });

  testWidgets('a doubt about a name is settled from its menu', (t) async {
    final port = FakeNeeds([
      _board(needs: [home(HomeAnswer.maybe, doubt: true)]),
    ]);
    await _show(t, port);
    expect(find.text('może masz: bateria, kupione 5 listopada'), findsOneWidget);
    for (final (item, call) in [
      ('Tak, to jest to', 'settle:kran:bateria:true'),
      ('To co innego', 'settle:kran:bateria:false'),
      ('Już nie mam', 'ranOut:bateria'),
    ]) {
      await t.tap(find.byKey(const Key('need-home-a')));
      await t.pumpAndSettle();
      await t.tap(find.text(item));
      await t.pumpAndSettle();
      expect(port.calls.last, call);
    }
  });

  testWidgets('how long a thing lasts is corrected in days or for good', (
    t,
  ) async {
    final port = FakeNeeds([
      _board(needs: [home(HomeAnswer.gone)]),
    ]);
    await _show(t, port);
    Future<void> open() async {
      await t.tap(find.byKey(const Key('need-home-a')));
      await t.pumpAndSettle();
      expect(find.text('Już nie mam'), findsNothing);
      await t.tap(find.text('Starcza na 30 dni. Zmień…'));
      await t.pumpAndSettle();
    }

    await open();
    await t.enterText(find.byKey(const Key('life-days')), '0');
    await t.tap(find.byKey(const Key('life-save')));
    await t.pumpAndSettle();
    expect(port.calls, isEmpty);
    await t.enterText(find.byKey(const Key('life-days')), '60');
    await t.tap(find.byKey(const Key('life-save')));
    await t.pumpAndSettle();
    await open();
    await t.tap(find.byKey(const Key('life-lasting')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('life-save')));
    await t.pumpAndSettle();
    expect(port.calls, ['life:bateria:60', 'life:bateria:lasting']);
  });
}
