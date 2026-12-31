import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_screen.dart';

import 'fake_money.dart';

// What is typed in a movement's form, or newer than it, is not lost. Made-up
// data throughout.

String note(WidgetTester tester, int id) => tester
    .widget<TextField>(find.byKey(Key('movement-note-$id')))
    .controller!
    .text;

Future<void> type(WidgetTester tester, String field, String text) async {
  await tester.enterText(find.byKey(Key('movement-$field')), text);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

/// The ledger read again, as after a change on the phone.
Future<void> readAgain(WidgetTester tester) async {
  moneyChangedBy(
    ProviderScope.containerOf(
      tester.element(find.byType(FinanceScreen)),
    ).invalidate,
  );
  await tester.pumpAndSettle();
}

/// [fuel] as the phone left it: another account, category and shop.
final fuelNow = MoneyMovement(
  id: fuel.id,
  at: fuel.at,
  day: fuel.day,
  amount: 99,
  kind: 'expense',
  accountId: 2,
  categoryId: 10,
  counterparty: 'Sklep Q',
  raw: fuel.raw,
  clarify: const ['category'],
);

final half = MoneyMovement(
  id: 31,
  at: DateTime.utc(2026, 12, 20, 9),
  day: '2026-12-20',
  amount: 250,
  accountId: 1,
  clarify: const ['category'],
  pair: 32,
);
final otherHalf = MoneyMovement(
  id: 32,
  at: DateTime.utc(2026, 12, 20, 9),
  day: '2026-12-20',
  amount: 250,
  kind: 'income',
  accountId: 2,
  clarify: const ['category'],
  pair: 31,
);
final joined = MoneyMovement(
  id: 41,
  at: DateTime.utc(2026, 12, 19, 9),
  day: '2026-12-19',
  amount: 250,
  accountId: 1,
  joinedTo: 40,
);

void main() {
  group('a write that ends late leaves the text typed in the next one', () {
    for (final (name, view, row, first, next, start) in [
      (
        'Zapisz in Ruchy',
        FinanceView.movements,
        'movement-row',
        fuel,
        23,
        'movement-save-21',
      ),
      (
        'Duplikat in Ruchy',
        FinanceView.movements,
        'movement-row',
        fuel,
        23,
        'movement-duplicate-21',
      ),
      (
        'Usuń in Ruchy',
        FinanceView.movements,
        'movement-row',
        fuel,
        23,
        'movement-delete-21',
      ),
      (
        'Rozłącz in Ruchy',
        FinanceView.movements,
        'movement-row',
        joined,
        23,
        'movement-split-41',
      ),
      (
        'Połącz in Ruchy, to the other half',
        FinanceView.movements,
        'movement-row',
        half,
        32,
        'movement-join-31',
      ),
      (
        'Zapisz in Do doprecyzowania',
        FinanceView.clarify,
        'clarify-row',
        fuel,
        22,
        'movement-save-21',
      ),
      (
        'Duplikat in Do doprecyzowania',
        FinanceView.clarify,
        'clarify-row',
        fuel,
        22,
        'movement-duplicate-21',
      ),
      (
        'Połącz in Do doprecyzowania',
        FinanceView.clarify,
        'clarify-row',
        half,
        22,
        'movement-join-31',
      ),
      (
        'Połącz there, to the other half',
        FinanceView.clarify,
        'clarify-row',
        half,
        32,
        'movement-join-31',
      ),
    ]) {
      testWidgets(name, (tester) async {
        final hold = Completer<void>();
        final money = FakeMoney()
          ..hold = hold
          ..all = [half, otherHalf, joined, fuel, groceries]
          ..clarifyList = [half, otherHalf, fuel, income];
        await pumpFinance(tester, view: view, money: money);
        await tap(tester, '$row-${first.id}');
        await tap(tester, start);
        if (start.contains('delete')) await tap(tester, 'money-remove-confirm');
        await tap(tester, '$row-$next');
        await type(tester, 'note-$next', 'nie zapisane');
        hold.complete();
        await tester.pumpAndSettle();
        expect(
          money.corrected.length + money.removed.length + money.joined.length,
          1,
        );
        expect(note(tester, next), 'nie zapisane');
      });
    }
  });

  group('a movement changed elsewhere', () {
    for (final (view, row) in [
      (FinanceView.movements, 'movement-row-21'),
      (FinanceView.clarify, 'clarify-row-21'),
    ]) {
      testWidgets('${view.name}: an untouched form says the newer data', (
        tester,
      ) async {
        final money = FakeMoney();
        await pumpFinance(tester, view: view, money: money);
        await tap(tester, row);
        money
          ..all = [fuelNow, income]
          ..clarifyList = [fuelNow, income];
        await readAgain(tester);
        await tap(tester, 'movement-save-21');
        final sent = money.corrected.single.$2;
        expect(sent['account_id'], 2);
        expect(sent['category_id'], 10);
        expect(sent['counterparty'], 'Sklep Q');
        expect(sent.containsKey('amount'), isFalse);
      });

      testWidgets('${view.name}: only what was typed goes over it', (
        tester,
      ) async {
        final money = FakeMoney();
        await pumpFinance(tester, view: view, money: money);
        await tap(tester, row);
        await type(tester, 'note-21', 'moje');
        money
          ..all = [fuelNow, income]
          ..clarifyList = [fuelNow, income];
        await readAgain(tester);
        expect(note(tester, 21), 'moje');
        await tap(tester, 'movement-save-21');
        final sent = money.corrected.single.$2;
        expect(sent['note'], 'moje');
        expect(sent['account_id'], 2);
        expect(sent['category_id'], 10);
        expect(sent['counterparty'], 'Sklep Q');
        expect(sent.containsKey('amount'), isFalse);
      });
    }

    testWidgets('in the dialog of a narrow page too', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      tester.view.physicalSize = const Size(800, 3000);
      await tester.pumpAndSettle();
      await tap(tester, 'movement-row-21');
      await type(tester, 'note-21', 'moje');
      money.all = [fuelNow, income];
      await readAgain(tester);
      await tap(tester, 'movement-save-21');
      final sent = money.corrected.single.$2;
      expect([sent['note'], sent['category_id']], ['moje', 10]);
      expect(sent.containsKey('amount'), isFalse);
    });

    testWidgets('settled there, the next question has its own form', (
      tester,
    ) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      money.clarifyList = [income];
      await readAgain(tester);
      await tap(tester, 'movement-save-22');
      expect(money.corrected.single.$1, 22);
      expect(money.corrected.single.$2['kind'], 'income');
      expect(money.corrected.single.$2['counterparty'], 'Firma');
    });
  });

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('text $scale fits beside the list at 900 px', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final money = FakeMoney()
        ..clarifyList = [
          MoneyMovement(
            id: 51,
            at: fuel.at,
            amount: 10,
            kind: 'unknown',
            clarify: const ['kind'],
          ),
        ];
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      tester.view.physicalSize = const Size(900, 3000);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('clarify-question')), findsOneWidget);
      await tap(tester, 'movement-save-51');
      expect(find.text('Wybierz rodzaj ruchu.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, 'finance-view-gem');
      expect(find.text('kandydat, testowany'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the whole plan is said beside the categories', (tester) async {
    await pumpFinance(tester, view: FinanceView.budget);
    expect(find.textContaining('Plan razem 900,00\u00a0zł.'), findsOneWidget);
  });
}
