import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/testing/fake_needs.dart';
import 'package:voice_agent/core/providers/needs_provider.dart';
import 'package:voice_agent/core/providers/pa_changes_provider.dart';
import 'package:voice_agent/core/providers/shopping_list_changes_provider.dart';
import 'package:voice_agent/core/widgets/needs.dart';

const _task = NeedSubject(
  kind: NeedSubjectKind.commitment,
  id: 'r1',
  name: 'Wymienić kran',
);

NeedBoard _board({
  bool buying = false,
  bool? switched,
  List<Need> needs = const [
    Need(id: 'n1', text: 'uszczelka', state: NeedState.proposed),
    Need(
      id: 'n2',
      text: 'taśma',
      state: NeedState.approved,
      place: NeedPlace.background,
    ),
    Need(id: 'n3', text: 'klej', state: NeedState.unneeded),
  ],
}) => NeedBoard(
  subject: _task,
  buying: buying,
  switched: switched ?? buying,
  missing: 1,
  waiting: 1,
  needs: needs,
);

Future<ProviderContainer> _pump(
  WidgetTester t,
  NeedsPort? port, {
  bool live = true,
  Widget? child,
}) async {
  // A phone's width: the answers must fit.
  t.view.physicalSize = const Size(360, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final container = ProviderContainer(
    overrides: [needsPortProvider.overrideWithValue(port)],
  );
  addTearDown(container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child:
                child ??
                NeedsPart(
                  kind: NeedSubjectKind.commitment,
                  id: 'r1',
                  live: live,
                ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester t, String key) async {
  await t.ensureVisible(find.byKey(Key(key)));
  await t.tap(find.byKey(Key(key)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the answers, the switch and a new need', (t) async {
    final pa = FakeNeeds([_board()]);
    final container = await _pump(t, pa);
    expect(
      find.text('POTRZEBNE · DO KUPIENIA 1, DO ODPOWIEDZI 1'),
      findsOneWidget,
    );
    expect(find.text('klej'), findsNothing);

    await _tap(t, 'need-approved-n1');
    await _tap(t, 'needs-buying-r1');
    expect(find.text('na liście'), findsNWidgets(2));
    await t.enterText(find.byKey(const Key('needs-add')), ' klucz ');
    await _tap(t, 'needs-add-send');
    expect(pa.calls, [
      'edit:n1:-:approved:-',
      'buying:r1:true',
      'add:r1:klucz:-',
    ]);
    expect(find.text('klucz'), findsOneWidget);
    // The list in the other tab reads itself again after each write.
    expect(container.read(shoppingListChangesProvider), 3);

    await _tap(t, 'needs-turned-down');
    expect(find.text('klej'), findsOneWidget);
  });

  testWidgets('a refused write is said, and the text stays', (t) async {
    final pa = FakeNeeds([_board()])..failNext = NeedsException('za długie');
    await _pump(t, pa);
    await t.enterText(find.byKey(const Key('needs-add')), 'klucz');
    await _tap(t, 'needs-add-send');
    expect(find.text('Nie zapisano: za długie'), findsOneWidget);
    expect(find.text('klucz'), findsOneWidget);
  });

  testWidgets('switched on by the matter, it is not switched off here', (
    t,
  ) async {
    await _pump(t, FakeNeeds([_board(buying: true, switched: false)]));
    expect(find.text('Włączone dla całej sprawy'), findsOneWidget);
    expect(
      t.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
  });

  testWidgets('an ingredient of a recipe is answered by its text', (t) async {
    final pa = FakeNeeds([
      _board(
        needs: const [Need(id: '', text: 'mleko', state: NeedState.proposed)],
      ),
    ]);
    await _pump(t, pa);
    await _tap(t, 'need-have-mleko');
    expect(pa.calls, ['add:r1:mleko:have']);
  });

  testWidgets('what is at home is corrected', (t) async {
    final pa = FakeNeeds([
      _board(
        needs: [
          Need(
            id: 'n1',
            text: 'kran',
            state: NeedState.proposed,
            home: NeedHome(
              answer: HomeAnswer.maybe,
              thing: 'bateria umywalkowa',
              since: DateTime(2026, 11, 5),
              doubt: true,
            ),
          ),
        ],
      ),
    ]);
    await _pump(t, pa);
    expect(
      find.text('może masz: bateria umywalkowa, kupione 5 listopada'),
      findsOneWidget,
    );
    await _tap(t, 'need-home-n1');
    await t.tap(find.text('To co innego'));
    await t.pumpAndSettle();
    expect(pa.calls, ['settle:kran:bateria umywalkowa:false']);
  });

  testWidgets('over, it only shows', (t) async {
    await _pump(t, FakeNeeds([_board()]), live: false);
    expect(find.text('uszczelka'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byKey(const Key('needs-add')), findsNothing);
    expect(find.byKey(const Key('need-approved-n1')), findsNothing);
  });

  testWidgets('over and with nothing needed it is not there', (t) async {
    await _pump(t, FakeNeeds(), live: false);
    expect(find.byKey(const Key('needs-part')), findsNothing);
  });

  testWidgets('nothing from an older personal-agent', (t) async {
    final pa = FakeNeeds([_board()])
      ..error = NeedsException('404', unsupported: true);
    await _pump(t, pa);
    expect(find.byKey(const Key('needs-part')), findsNothing);
  });

  testWidgets('a failed read asks to read again', (t) async {
    final pa = FakeNeeds([_board()])..error = NeedsException('offline');
    await _pump(t, pa);
    pa.error = null;
    await _tap(t, 'needs-retry');
    expect(find.text('uszczelka'), findsOneWidget);
  });

  testWidgets('read again when personal-agent says so', (t) async {
    final pa = FakeNeeds([_board(needs: const [])]);
    final container = await _pump(t, pa);
    expect(find.text('uszczelka'), findsNothing);
    pa.boards['r1'] = _board();
    container.read(paChangeProvider.notifier).state = const PaChange(
      seq: 1,
      areas: {'shopping'},
    );
    await t.pumpAndSettle();
    expect(find.text('uszczelka'), findsOneWidget);
  });

  testWidgets('the background is folded, and answered in place', (t) async {
    final pa = FakeNeeds([_board()]);
    await _pump(t, pa, child: const NeedsBackground());
    expect(find.text('W tle (2)'), findsOneWidget);
    expect(find.text('uszczelka'), findsNothing);
    await _tap(t, 'needs-background');
    expect(find.text('Wymienić kran'), findsOneWidget);
    await _tap(t, 'need-unneeded-n1');
    expect(find.text('W tle (1)'), findsOneWidget);
    expect(pa.calls, ['edit:n1:-:unneeded:-']);
  });
}
