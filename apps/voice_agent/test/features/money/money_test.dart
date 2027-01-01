import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/features/money/domain/money.dart';
import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:voice_agent/core/providers/pa_changes_provider.dart';
import 'package:voice_agent/features/money/presentation/money_providers.dart';
import 'package:voice_agent/features/money/presentation/money_row.dart';
import 'package:voice_agent/features/money/presentation/money_screen.dart';
import 'package:voice_agent/features/money/presentation/money_words.dart';
import 'package:voice_agent/features/money/presentation/movement_screen.dart';

/// Records the writes as the bodies personal-agent would get. Every amount
/// and name here is made up.
class _Money implements MoneyRepository {
  _Money(this.open);

  List<MoneyMovement> open;
  final calls = <String>[];
  Map<String, dynamic>? sent;
  Object? error;
  bool noAccounts = false;

  void _say(String call) {
    final e = error;
    if (e != null) throw e;
    calls.add(call);
  }

  @override
  Future<List<MoneyAccount>> accounts() async => [
    if (!noAccounts) ...const [
      MoneyAccount(id: 1, name: 'Konto A', primary: true),
      MoneyAccount(id: 2, name: 'Portfel', kind: 'cash'),
      MoneyAccount(id: 3, name: 'Konto B'),
    ],
  ];

  @override
  Future<List<MoneyCategory>> categories() async => const [
    MoneyCategory(id: 10, name: 'Jedzenie'),
    MoneyCategory(id: 11, name: 'Dom'),
    MoneyCategory(id: 20, name: 'Pensja', kind: 'income'),
  ];

  @override
  Future<List<MoneyMovement>> movements(MovementsQuery query) async {
    expect(query.clarify, isTrue);
    return open;
  }

  @override
  Future<MoneyMovement> add(MovementEdit edit) async {
    _say('add');
    sent = edit.toPost();
    return MoneyMovement(
      id: 99,
      at: DateTime(2026),
      amount: edit.amount!,
      kind: edit.kind!,
    );
  }

  @override
  Future<MoneyMovement> correct(MoneyMovement was, MovementEdit edit) async {
    _say('correct ${was.id}');
    sent = edit.toPatch(was);
    open = [
      for (final m in open)
        if (m.id != was.id) m,
    ];
    return was;
  }

  @override
  Future<void> remove(int id) async => _say('remove $id');

  @override
  Future<MoneyMovement> join(int id, int other) async {
    _say('join $id $other');
    open = const [];
    return MoneyMovement(
      id: 50,
      at: DateTime(2026),
      amount: 100,
      kind: 'transfer',
    );
  }

  @override
  Future<void> split(int id) async => _say('split $id');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

MoneyMovement _m(Map<String, dynamic> more) => MoneyMovement.fromMap({
  'id': 1,
  'at': '2026-12-30T10:00:00Z',
  'amount': 12.5,
  'currency': 'PLN',
  'kind': 'expense',
  'account_id': 1,
  'state': 'new',
  'counterparty': 'Sklep X',
  'raw': 'Zapłacono 12,50 w Sklep X',
  'clarify': ['category'],
  ...more,
});

Future<void> _pump(WidgetTester tester, _Money repo, String at) async {
  tester.view
    ..physicalSize = const Size(1000, 2600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: MoneyRow()),
      ),
      GoRoute(
        path: '/money',
        builder: (_, _) => const MoneyScreen(),
        routes: [
          GoRoute(path: 'new', builder: (_, _) => const MovementScreen()),
          GoRoute(
            path: ':id',
            builder: (_, s) =>
                MovementScreen(id: int.parse(s.pathParameters['id']!)),
          ),
        ],
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [moneyRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  if (at != '/') {
    router.push(at);
    await tester.pumpAndSettle();
  }
}

Future<void> _pick(WidgetTester tester, Finder field, String item) async {
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

void main() {
  test('amounts are read and said the Polish way', () {
    expect(parseAmount('1 234,50 zł'), 1234.5);
    expect(parseAmount('0'), isNull);
    expect(parseAmount('abc'), isNull);
    expect(amountField(12.5), '12,50');
    expect(movementAmount(_m({'amount': 1234.5})), '−1\u00a0234,50\u00a0zł');
    expect(movementsCount(3), '3 ruchy');
    expect(movementsCount(12), '12 ruchów');
  });

  testWidgets('Dziś says how many wait, without amounts', (tester) async {
    await _pump(tester, _Money([_m({})]), '/');
    expect(find.text('1 ruch do doprecyzowania'), findsOneWidget);
    expect(find.textContaining('12,50'), findsNothing);
  });

  testWidgets('what the bank sent meanwhile shows by itself', (tester) async {
    final repo = _Money([]);
    await _pump(tester, repo, '/');
    expect(find.text('Nic do doprecyzowania'), findsOneWidget);
    repo.open = [_m({})];
    final c = ProviderScope.containerOf(tester.element(find.byType(MoneyRow)));
    c.read(paChangeProvider.notifier).state = const PaChange(
      seq: 1,
      areas: {'finance'},
    );
    await tester.pumpAndSettle();
    expect(find.text('1 ruch do doprecyzowania'), findsOneWidget);
  });

  testWidgets('without an account Dziś shows nothing', (tester) async {
    await _pump(tester, _Money([])..noAccounts = true, '/');
    expect(find.byKey(const Key('today-money')), findsNothing);
  });

  testWidgets('a movement is settled with its suggested category and leaves '
      'the list', (tester) async {
    final repo = _Money([
      _m({
        'suggestion': {'category_id': 10, 'place': 'Sklep na rogu'},
      }),
    ]);
    await _pump(tester, repo, '/money');
    await tester.tap(find.byKey(const Key('money-movement-1')));
    await tester.pumpAndSettle();
    expect(find.text('Zapłacono 12,50 w Sklep X'), findsOneWidget);
    await tester.tap(find.byKey(const Key('movement-remember')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('movement-save')));
    await tester.pumpAndSettle();
    expect(repo.sent!['category_id'], 10);
    expect(repo.sent!['remember'], isTrue);
    expect(repo.sent!.containsKey('amount'), isFalse);
    expect(find.text('Wszystko doprecyzowane.'), findsOneWidget);
  });

  testWidgets('a movement of unknown kind is not saved without one', (
    tester,
  ) async {
    final repo = _Money([
      _m({
        'kind': 'unknown',
        'clarify': ['kind'],
      }),
    ]);
    await _pump(tester, repo, '/money/1');
    await tester.tap(find.byKey(const Key('movement-save')));
    await tester.pumpAndSettle();
    expect(find.text('Wybierz rodzaj ruchu.'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('an unknown card is taught to the picked account', (
    tester,
  ) async {
    final repo = _Money([
      _m({
        'account_id': null,
        'category_id': 10,
        'clarify': ['unknown_card:0000'],
      }),
    ]);
    await _pump(tester, repo, '/money/1');
    await _pick(
      tester,
      find.byKey(const ValueKey('movement-account-null')),
      'Konto B',
    );
    expect(find.textContaining('kartę ••0000'), findsOneWidget);
    await tester.tap(find.byKey(const Key('movement-save')));
    await tester.pumpAndSettle();
    expect(repo.sent!['account_id'], 3);
    expect(repo.sent!['remember_account'], isTrue);
  });

  testWidgets('two halves of an own transfer are one row, joined with Cofnij', (
    tester,
  ) async {
    final repo = _Money([
      _m({'id': 1, 'amount': 100, 'pair': 2}),
      _m({
        'id': 2,
        'amount': 100,
        'pair': 1,
        'kind': 'income',
        'account_id': 3,
      }),
    ]);
    await _pump(tester, repo, '/money');
    expect(find.byKey(const Key('money-movement-2')), findsNothing);
    await tester.tap(find.byKey(const Key('money-movement-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Konto B'), findsOneWidget);
    await tester.tap(find.byKey(const Key('movement-join')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cofnij'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['join 1 2', 'split 50']);
  });

  testWidgets('cash typed by hand; no amount is not sent; Cofnij removes it', (
    tester,
  ) async {
    final repo = _Money([]);
    await _pump(tester, repo, '/');
    await tester.tap(find.byKey(const Key('today-money-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('movement-save')));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);

    await tester.enterText(find.byKey(const Key('movement-amount')), '20,5');
    await _pick(
      tester,
      find.byKey(const ValueKey('movement-category-false')),
      'Dom',
    );
    await tester.tap(find.byKey(const Key('movement-save')));
    await tester.pumpAndSettle();
    expect(repo.sent!['amount'], 20.5);
    expect(repo.sent!['account_id'], 2, reason: 'cash first');
    expect(repo.sent!['category_id'], 11);
    await tester.tap(find.text('Cofnij'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['add', 'remove 99']);
  });

  testWidgets('a refused write keeps the form and says why', (tester) async {
    final repo = _Money([_m({})])..error = MoneyException('nie teraz');
    await _pump(tester, repo, '/money/1');
    await tester.enterText(find.byKey(const Key('movement-note')), 'moje');
    await tester.tap(find.byKey(const Key('movement-save')));
    await tester.pumpAndSettle();
    expect(find.text('Nie zapisano: nie teraz'), findsOneWidget);
    expect(find.text('moje'), findsOneWidget);
  });

  testWidgets('a settled movement opened again says so', (tester) async {
    await _pump(tester, _Money([]), '/money/7');
    expect(find.text('Ten ruch jest już doprecyzowany.'), findsOneWidget);
  });
}
