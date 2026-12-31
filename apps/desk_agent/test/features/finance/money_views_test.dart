import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/finance/domain/gem.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_screen.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';

import 'fake_money.dart';

/// Chooses the movement [id] in the list of Do doprecyzowania.
Future<void> choose(WidgetTester tester, int id) async {
  await tester.tap(find.byKey(Key('clarify-row-$id')));
  await tester.pumpAndSettle();
}

void main() {
  group('Do doprecyzowania', () {
    testWidgets('a movement: what it said, what is open, the suggestion', (
      tester,
    ) async {
      await pumpFinance(tester, view: FinanceView.clarify);
      expect(find.text('Do doprecyzowania 2'), findsOneWidget);
      expect(find.text('Bank X: 123,45 PLN karta zbliżeniowa'), findsOneWidget);
      expect(find.text('−123,45\u00a0zł'), findsOneWidget);
      expect(
        find.textContaining('kategoria', findRichText: true),
        findsWidgets,
      );
      // The first question, beside the list of both.
      expect(find.text('1 z 2'), findsOneWidget);
      expect(find.text('Jaka to kategoria?'), findsNWidgets(2));
      expect(find.text('Na które konto?'), findsOneWidget);
      // The place's category is picked already.
      final menu = tester.widget<DropdownMenu<int>>(
        find.byKey(const Key('movement-category-21-expense')),
      );
      expect(menu.initialSelection, 11);
      expect(
        find.textContaining('Telefon był w: Stacja Y · podpowiedź: Paliwo'),
        findsOneWidget,
      );
      await choose(tester, 22);
      expect(find.text('2 z 2'), findsOneWidget);
      expect(
        find.textContaining(
          'nieznane konto docelowe „Inne konto”',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('Zapisz confirms with the category and remembers it', (
      tester,
    ) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      await tester.enterText(
        find.byKey(const Key('movement-counterparty-21')),
        'Stacja Y',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('movement-remember-21')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('movement-save-21')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$1, 21);
      expect(money.corrected.single.$2, {
        'kind': 'expense',
        'account_id': 1,
        'category_id': 11,
        'counterparty': 'Stacja Y',
        'note': '',
        'remember': true,
      });
      // Settled: it leaves the list, and the next one comes.
      expect(find.text('Bank X: 123,45 PLN karta zbliżeniowa'), findsNothing);
      expect(find.byKey(const Key('movement-save-22')), findsOneWidget);
      expect(find.text('Do doprecyzowania 1'), findsOneWidget);
    });

    testWidgets('a category picked from the list; income lists income', (
      tester,
    ) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      await choose(tester, 22);
      await tester.tap(find.byKey(const Key('movement-category-22-income')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pensja').hitTestable().first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('movement-save-22')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$1, 22);
      expect(money.corrected.single.$2['category_id'], 12);
      expect(money.corrected.single.$2['kind'], 'income');
    });

    testWidgets('a transfer asks for the other account, no category', (
      tester,
    ) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('movement-kind-21')),
          matching: find.text('Przelew własny'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('movement-to-account-21')), findsOneWidget);
      expect(
        find.byKey(const Key('movement-category-21-expense')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('movement-to-account-21')));
      await tester.pumpAndSettle();
      // The open list's entry, not the copies a menu measures its width by.
      await tester.tap(find.text('Skarbonka · ING').hitTestable().first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('movement-save-21')));
      await tester.pumpAndSettle();
      final body = money.corrected.single.$2;
      expect(body['kind'], 'transfer');
      expect(body['to_account_id'], 2);
      expect(body.containsKey('category_id'), isFalse);
    });

    testWidgets('Duplikat, and Usuń after a confirmation', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      await tester.tap(find.byKey(const Key('movement-duplicate-21')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$1, 21);
      expect(money.corrected.single.$2, {'state': 'duplicate'});

      await tester.tap(find.byKey(const Key('movement-delete-22')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Usunąć ruch'), findsOneWidget);
      await tester.tap(find.text('Nie'));
      await tester.pumpAndSettle();
      expect(money.removed, isEmpty);
      await tester.tap(find.byKey(const Key('movement-delete-22')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('money-remove-confirm')));
      await tester.pumpAndSettle();
      expect(money.removed, [22]);
    });

    testWidgets('two halves of an own transfer are joined by one click, and '
        'Cofnij takes it back', (tester) async {
      final out = MoneyMovement(
        id: 31,
        at: DateTime.utc(2026, 12, 20, 9),
        amount: 250,
        accountId: 1,
        clarify: const ['category'],
        pair: 32,
      );
      final came = MoneyMovement(
        id: 32,
        at: DateTime.utc(2026, 12, 21, 9),
        amount: 250,
        kind: 'income',
        accountId: 2,
        clarify: const ['category'],
        pair: 31,
      );
      final money = FakeMoney()..clarifyList = [came, out];
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      // Each row says the pair; the question shows its two halves.
      expect(find.textContaining('Główne → Skarbonka'), findsNWidgets(2));
      expect(find.text('Czy to przelew własny?'), findsOneWidget);
      expect(find.text('−250,00\u00a0zł'), findsOneWidget);
      await choose(tester, 31);
      await tester.tap(find.byKey(const Key('movement-join-31')));
      await tester.pumpAndSettle();
      expect(money.joined, ['31+32']);
      await tester.tap(find.text('Cofnij'));
      await tester.pumpAndSettle();
      expect(money.joined.last, 'split 31');
    });

    testWidgets('an unknown card is remembered with the account picked', (
      tester,
    ) async {
      final money = FakeMoney()
        ..clarifyList = [
          MoneyMovement(
            id: 33,
            at: DateTime.utc(2026, 12, 20, 9),
            amount: 9,
            clarify: const ['account', 'category', 'unknown_card:4242'],
          ),
        ];
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      expect(find.textContaining('nieznana karta ••4242'), findsOneWidget);
      const box = Key('movement-remember-account-33');
      expect(find.byKey(box), findsNothing);
      await tester.tap(find.byKey(const Key('movement-account-33')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Główne · ING').last);
      await tester.pumpAndSettle();
      expect(find.byKey(box), findsOneWidget);
      await tester.tap(find.byKey(const Key('movement-save-33')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$2, containsPair('remember_account', true));
      expect(money.corrected.single.$2, containsPair('account_id', 1));
    });

    testWidgets('money that came in, as an own transfer, came into the other '
        'side', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      await choose(tester, 22);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('movement-kind-22')),
          matching: find.text('Przelew własny'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('movement-save-22')));
      await tester.pumpAndSettle();
      final sent = money.corrected.single.$2;
      expect(sent['to_account_id'], 1);
      expect(sent['clear'], contains('account_id'));
    });

    testWidgets('away from an own transfer, money that came in is on its own '
        'account again; the menus show what is saved', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      await choose(tester, 22);
      Future<void> kind(String label) async {
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('movement-kind-22')),
            matching: find.text(label),
          ),
        );
        await tester.pumpAndSettle();
      }

      String shown(String key) => tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(Key(key)),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text;

      expect(shown('movement-account-22'), 'Główne');
      await kind('Przelew własny');
      expect(shown('movement-account-22'), isEmpty);
      expect(shown('movement-to-account-22'), 'Główne');
      // A source picked, then the kind changed: the source does not stay.
      await tester.tap(find.byKey(const Key('movement-account-22')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skarbonka · ING').hitTestable().first);
      await tester.pumpAndSettle();
      await kind('Wydatek');
      expect(shown('movement-account-22'), 'Główne');
      await tester.tap(find.byKey(const Key('movement-save-22')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$2['account_id'], 1);
    });

    testWidgets('another question asks about what is typed; Zapisz there '
        'saves it and goes on', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      await tester.enterText(
        find.byKey(const Key('movement-note-21')),
        'nie zapisane',
      );
      await choose(tester, 22);
      expect(find.byKey(const Key('movement-unsaved')), findsOneWidget);
      await tester.tap(find.byKey(const Key('movement-unsaved-save')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$2['note'], 'nie zapisane');
      expect(find.byKey(const Key('movement-note-22')), findsOneWidget);
      expect(find.byKey(const Key('clarify-row-21')), findsNothing);
    });

    testWidgets('a narrow page has a card for each; what is typed stays both '
        'ways', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      String note(int id) => tester
          .widget<TextField>(find.byKey(Key('movement-note-$id')))
          .controller!
          .text;
      Future<void> width(double w) async {
        tester.view.physicalSize = Size(w, 3000);
        await tester.pumpAndSettle();
      }

      await tester.enterText(
        find.byKey(const Key('movement-note-21')),
        'pierwszy',
      );
      await width(800);
      expect(find.byKey(const Key('clarify-question')), findsNothing);
      expect(note(21), 'pierwszy');
      await tester.enterText(
        find.byKey(const Key('movement-note-22')),
        'drugi',
      );
      await tester.pumpAndSettle();
      // Two texts, one place beside the list: the cards stay.
      await width(1280);
      expect(find.byKey(const Key('clarify-question')), findsNothing);
      expect([note(21), note(22)], ['pierwszy', 'drugi']);
      await tester.tap(find.byKey(const Key('movement-save-22')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$2['note'], 'drugi');
      expect(find.byKey(const Key('clarify-question')), findsOneWidget);
      expect(note(21), 'pierwszy');
    });

    testWidgets('nothing open', (tester) async {
      final money = FakeMoney()..clarifyList = [];
      await pumpFinance(tester, view: FinanceView.clarify, money: money);
      expect(find.textContaining('Nic do doprecyzowania'), findsOneWidget);
      expect(find.text('Do doprecyzowania'), findsOneWidget);
    });
  });

  group('Ruchy', () {
    testWidgets('the month with its filters; bulk confirm of the plain new', (
      tester,
    ) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      expect(find.text('grudzień 2026'), findsOneWidget);
      expect(money.queries.last.from, '2026-12-01');
      expect(money.queries.last.to, '2026-12-31');
      expect(find.byKey(const Key('movement-row-23')), findsOneWidget);
      expect(find.text('Główne → Skarbonka'), findsOneWidget);
      expect(find.text('do ustalenia'), findsNWidgets(2));
      expect(find.textContaining('potwierdzony'), findsOneWidget);
      // By day, each with its sum: the transfer's day has none.
      expect(find.text('niedziela 20 grudnia'), findsOneWidget);
      // The day's sum and the row.
      expect(find.text(signedZl(-123.45)), findsNWidgets(2));
      expect(find.text('piątek 18 grudnia'), findsOneWidget);
      expect(find.text(signedZl(3000)), findsWidgets);
      expect(find.text('czwartek 10 grudnia'), findsOneWidget);

      await tester.tap(find.text('Potwierdź 1 ruch bez wątpliwości'));
      await tester.pumpAndSettle();
      expect(money.confirmed.single, [24]);

      await tester.tap(find.text('Nowe'));
      await tester.pumpAndSettle();
      expect(money.queries.last.state, 'new');

      await tester.tap(find.byKey(const Key('money-month-back')));
      await tester.pumpAndSettle();
      expect(find.text('listopad 2026'), findsOneWidget);
      expect(money.queries.last.from, '2026-11-01');
    });

    testWidgets('own transfers can be hidden; a joined half is taken apart', (
      tester,
    ) async {
      final money = FakeMoney()
        ..all = [
          transfer,
          groceries,
          MoneyMovement(
            id: 41,
            at: DateTime.utc(2026, 12, 10, 13),
            day: '2026-12-10',
            amount: 500,
            kind: 'income',
            accountId: 2,
            state: 'duplicate',
            joinedTo: 24,
          ),
        ];
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      await tester.tap(find.byKey(const Key('movements-transfers')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('movement-row-24')), findsNothing);
      expect(find.byKey(const Key('movement-row-41')), findsNothing);
      expect(find.byKey(const Key('movement-row-23')), findsOneWidget);
      await tester.tap(find.byKey(const Key('movements-transfers')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('movement-row-41')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('movement-split-41')));
      await tester.pumpAndSettle();
      expect(money.joined, ['split 24']);
    });

    const beside = Key('movement-beside');

    testWidgets('a row is corrected beside the list; its amount too', (
      tester,
    ) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      expect(find.byKey(beside), findsNothing);
      await tester.tap(find.byKey(const Key('movement-row-23')));
      await tester.pumpAndSettle();
      expect(find.byKey(beside), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.enterText(
        find.byKey(const Key('movement-amount-23')),
        '85,5',
      );
      await tester.tap(find.byKey(const Key('movement-save-23')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$1, 23);
      expect(money.corrected.single.$2['amount'], 85.5);
      expect(money.corrected.single.$2['category_id'], 10);
      expect(money.corrected.single.$2.containsKey('at'), isFalse);
      // Settled: it closed, and nothing is left to ask about.
      expect(find.byKey(beside), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FinanceScreen)),
      );
      expect(container.read(unsavedEditProvider), isNull);
    });

    testWidgets('on a narrow page a row opens in a dialog', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      tester.view.physicalSize = const Size(800, 3000);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('movement-row-23')));
      await tester.pumpAndSettle();
      expect(find.text('Ruch −80,00\u00a0zł'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('movement-amount-23')),
        '85,5',
      );
      await tester.tap(find.byKey(const Key('movement-save-23')));
      await tester.pumpAndSettle();
      expect(money.corrected.single.$2['amount'], 85.5);
      // The dialog closed.
      expect(find.text('Ruch −80,00\u00a0zł'), findsNothing);
    });

    testWidgets('unsaved text is asked about before another row, and stays '
        'through a narrow window, another month and the views', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FinanceScreen)),
      );
      final list = container.read(shortcutTargetsProvider).list!;
      const note = Key('movement-note-23');
      String typed() =>
          tester.widget<TextField>(find.byKey(note)).controller!.text;
      await tester.tap(find.byKey(const Key('movement-row-23')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(note), 'nie zapisane');
      await tester.pumpAndSettle();
      expect(container.read(unsavedEditProvider), startsWith('ruch '));

      // The cursor goes on: asked, and back.
      list.move(1);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('movement-unsaved')), findsOneWidget);
      await tester.tap(find.text('Wróć'));
      await tester.pumpAndSettle();
      expect(list.cursorId, 'movement-23');
      expect(typed(), 'nie zapisane');

      await tester.tap(find.byKey(const Key('finance-view-gem')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Najpierw zapisz'), findsOneWidget);
      expect(typed(), 'nie zapisane');

      tester.view.physicalSize = const Size(800, 3000);
      await tester.pumpAndSettle();
      expect(typed(), 'nie zapisane');
      tester.view.physicalSize = const Size(1280, 3000);
      await tester.pumpAndSettle();
      expect(typed(), 'nie zapisane');

      money.all = [transfer];
      await tester.tap(find.byKey(const Key('money-month-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('movement-row-23')), findsNothing);
      expect(typed(), 'nie zapisane');

      // Dropped, the next one takes its place.
      await tester.tap(find.byKey(const Key('movement-row-24')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('movement-unsaved-discard')));
      await tester.pumpAndSettle();
      expect(find.byKey(note), findsNothing);
      expect(find.byKey(const Key('movement-note-24')), findsOneWidget);
      expect(money.corrected, isEmpty);
      expect(container.read(unsavedEditProvider), isNull);
    });

    testWidgets('the arrows choose, Enter goes to the form, one plain new is '
        'confirmed on its row', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      final list = ProviderScope.containerOf(
        tester.element(find.byType(FinanceScreen)),
      ).read(shortcutTargetsProvider).list!;
      list.move(1);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('movement-note-21')), findsOneWidget);
      list.move(1);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('movement-note-22')), findsOneWidget);
      list.current!.row.onOpen!();
      await tester.pumpAndSettle();
      final first = tester.widget<TextField>(
        find.byKey(const Key('movement-counterparty-22')),
      );
      expect(first.focusNode!.hasFocus, isTrue);
      // What is open is not confirmed as it is.
      expect(find.byKey(const Key('movement-confirm-21')), findsNothing);
      await tester.tap(find.byKey(const Key('movement-confirm-24')));
      await tester.pumpAndSettle();
      expect(money.confirmed.single, [24]);
    });

    testWidgets('a movement typed by hand', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.movements, money: money);
      await tester.tap(find.byKey(const Key('movements-add')));
      await tester.pumpAndSettle();
      expect(find.text('Nowy ruch'), findsOneWidget);
      // No amount: refused before it is sent.
      await tester.tap(find.byKey(const Key('movement-save-0')));
      await tester.pumpAndSettle();
      expect(find.text('Wpisz kwotę większą od zera.'), findsOneWidget);
      expect(money.added, isEmpty);

      await tester.enterText(find.byKey(const Key('movement-amount-0')), '42');
      await tester.enterText(
        find.byKey(const Key('movement-day-0')),
        '2026-12-05',
      );
      await tester.enterText(find.byKey(const Key('movement-note-0')), 'targ');
      await tester.tap(find.byKey(const Key('movement-save-0')));
      await tester.pumpAndSettle();
      expect(money.added.single, {
        'at': DateTime(2026, 12, 5, 12).toUtc().toIso8601String(),
        'amount': 42.0,
        'currency': 'PLN',
        'kind': 'expense',
        'account_id': 1,
        'note': 'targ',
      });
    });
  });

  group('Budżet', () {
    testWidgets('the month, the categories against plan, cushion, limits', (
      tester,
    ) async {
      await pumpFinance(tester, view: FinanceView.budget);
      expect(find.text(zl(3000)), findsWidgets);
      expect(find.text(signedZl(1796.55)), findsOneWidget);
      expect(find.text('Wydatki · plan ${zl(900)}'), findsOneWidget);
      expect(
        find.textContaining('bez kategorii ${zl(123.45)}'),
        findsOneWidget,
      );
      expect(find.text('2 ruchy'), findsOneWidget);
      expect(find.text('Paliwo ${signedZl(50)}'), findsOneWidget);
      // Over the plan: first, and red.
      expect(find.text('Paliwo (2)'), findsOneWidget);
      expect(find.text(signedZl(-50)), findsOneWidget);
      expect(find.text('Wpływy według kategorii'), findsOneWidget);
      expect(find.byKey(const Key('budget-months')), findsOneWidget);
      expect(find.text('Cel ${zl(10000)}; saldo nieznane.'), findsOneWidget);
      expect(find.text('Wpisz saldo'), findsOneWidget);
      expect(find.text('zostało ${zl(15000)}'), findsOneWidget);
      expect(find.text('wpłacono ${zl(5000)} z ${zl(20000)}'), findsOneWidget);
      expect(
        find.text('Wpisz saldo konta Skarbonka, żeby policzyć poduszkę.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Wpłać ${zl(1796.55)} na IKE; w tym roku zostało ${zl(15000)} limitu.',
        ),
        findsOneWidget,
      );
      expect(find.text(zl(5000)), findsWidgets);
      expect(find.text('saldo nieustawione'), findsNWidgets(2));
    });

    testWidgets('the newest movements of the month; one opens Ruchy past its '
        'filters', (tester) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.budget, money: money);
      final latest = find.byKey(const Key('budget-latest'));
      expect(
        find.descendant(of: latest, matching: find.text('Sklep Z')),
        findsOneWidget,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FinanceScreen)),
      );
      container.read(movementsStateProvider.notifier).state = 'duplicate';
      await tester.tap(find.byKey(const Key('budget-movement-23')));
      await tester.pumpAndSettle();
      expect(container.read(financeViewProvider), FinanceView.movements);
      expect(money.queries.last.state, isNull);
      expect(find.byKey(const Key('movement-row-23')), findsOneWidget);
    });

    testWidgets('a plan and the cushion balance are typed here', (
      tester,
    ) async {
      final money = FakeMoney();
      await pumpFinance(tester, view: FinanceView.budget, money: money);
      await tester.tap(find.byKey(const Key('plan-11')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('plan-field')), '300');
      await tester.tap(find.byKey(const Key('plan-save')));
      await tester.pumpAndSettle();
      expect(money.plans.single, (11, 300.0));

      await tester.tap(find.byKey(const Key('plan-10')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('plan-field')), '');
      await tester.tap(find.byKey(const Key('plan-save')));
      await tester.pumpAndSettle();
      expect(money.plans.last, (10, null));

      await tester.tap(find.byKey(const Key('cushion-balance-2')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('balance-field')),
        '2 500,50',
      );
      await tester.tap(find.byKey(const Key('balance-save')));
      await tester.pumpAndSettle();
      expect(money.balances.single, (2, 2500.5));
    });

    testWidgets('the link to Do doprecyzowania', (tester) async {
      await pumpFinance(tester, view: FinanceView.budget);
      await tester.tap(find.byKey(const Key('budget-to-clarify')));
      await tester.pumpAndSettle();
      expect(find.text('Bank X: 123,45 PLN karta zbliżeniowa'), findsOneWidget);
    });
  });

  group('GEM', () {
    testWidgets('signal, preview marked, next check, accounts, history', (
      tester,
    ) async {
      await pumpFinance(tester, view: FinanceView.gem);
      expect(find.text('Sygnał za listopad 2026'), findsOneWidget);
      expect(
        find.textContaining('w następnym miesiącu: grudzień 2026'),
        findsOneWidget,
      );
      expect(find.text('Fund B (BBB)'), findsWidgets);
      expect(
        find.text('Instrument nie wybrany: ustaw go w regule.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Test bezwzględny: Fund A ${pct(8)} wobec bonów ${pct(3.5)}: '
          'zdany, akcje.',
        ),
        findsOneWidget,
      );
      // The preview points elsewhere: marked.
      expect(find.text('Podgląd: grudzień 2026'), findsOneWidget);
      expect(find.text('Zmiana: obecny sygnał to Fund B.'), findsOneWidget);
      final box = tester.widget<Container>(
        find.byKey(const Key('gem-preview-pick')),
      );
      final scheme = Theme.of(
        tester.element(find.byKey(const Key('gem-preview-pick'))),
      ).colorScheme;
      expect(
        (box.decoration! as BoxDecoration).color,
        scheme.tertiaryContainer,
      );
      expect(
        find.textContaining('31 gru 2026', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('niezgodne'), findsOneWidget);
      expect(find.text('zgodne'), findsOneWidget);
      expect(
        find.text('Sprzedaj całość AA1 (4 j., ok. ${zl(9000)})'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Wybierz instrument dla Fund B'),
        findsOneWidget,
      );
      // The steps in their order.
      expect(
        tester.getTopLeft(find.text('krok 1')).dy,
        lessThan(tester.getTopLeft(find.text('krok 2')).dy),
      );
      expect(
        tester.getTopLeft(find.textContaining('Sprzedaj całość')).dy,
        lessThan(
          tester.getTopLeft(find.textContaining('Wybierz instrument')).dy,
        ),
      );
      expect(find.text('1 z 2'), findsOneWidget);
      // October pointed elsewhere: this signal is one month old.
      expect(find.text('1 miesiąc'), findsOneWidget);
      expect(find.byKey(const Key('gem-changed-2026-11')), findsNothing);
      expect(find.text('październik 2026'), findsOneWidget);
      expect(find.byKey(const Key('gem-backtest')), findsOneWidget);
      expect(
        find.text('Kandydat: Fund B (BBB) → instrument nie wybrany'),
        findsOneWidget,
      );
    });

    testWidgets('a changed month is marked in the history', (tester) async {
      final gem = FakeGem()
        ..next = GemReport(
          settings: gemReport.settings,
          history: const [
            GemSignal(
              month: '2026-11',
              isFinal: true,
              pick: 'BBB',
              changed: true,
            ),
          ],
        );
      await pumpFinance(tester, view: FinanceView.gem, gem: gem);
      expect(find.byKey(const Key('gem-changed-2026-11')), findsOneWidget);
      expect(
        find.textContaining('Nie ma jeszcze ostatecznego'),
        findsOneWidget,
      );
      expect(find.text('Bez notowań nie ma podglądu.'), findsOneWidget);
    });

    testWidgets('the rule is changed in a dialog', (tester) async {
      final gem = FakeGem();
      await pumpFinance(tester, view: FinanceView.gem, gem: gem);
      await tester.ensureVisible(find.byKey(const Key('gem-edit')));
      await tester.tap(find.byKey(const Key('gem-edit')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('gem-buy-BBB')), 'bb1');
      await tester.enterText(find.byKey(const Key('gem-window')), '30');
      await tester.tap(find.byKey(const Key('gem-save')));
      await tester.pumpAndSettle();
      expect(find.text('Okno: od 1 do 24 miesięcy.'), findsOneWidget);
      expect(gem.saved, isEmpty);
      await tester.enterText(find.byKey(const Key('gem-window')), '6');
      await tester.tap(find.byKey(const Key('gem-save')));
      await tester.pumpAndSettle();
      final s = gem.saved.single;
      expect(s.windowMonths, 6);
      expect(s.candidates.last.buy, 'BB1');
      expect(s.candidates.first.buy, 'AA1');
      expect(s.absoluteOn, 'AAA');
      expect(s.accounts, ['IKE', 'IKZE']);
    });
  });

  group('words', () {
    test('what is open', () {
      expect(clarifyLabel('kind'), 'rodzaj ruchu');
      expect(clarifyLabel('to_account'), 'konto docelowe');
      expect(
        clarifyLabel('unknown_account:Konto Q'),
        startsWith('nieznane konto „Konto Q”'),
      );
      expect(clarifyLabel('something_new'), 'something_new');
    });

    test('advice', () {
      expect(
        adviceText(const Advice(kind: 'deficit', amount: 120)),
        'Wydatki przewyższyły wpływy o ${zl(120)}.',
      );
      expect(
        adviceText(
          const Advice(
            kind: 'cushion',
            account: 'Skarbonka',
            amount: 500,
            left: 2000,
          ),
        ),
        'Odłóż ${zl(500)} na poduszkę (Skarbonka); brakuje jej ${zl(2000)}.',
      );
      expect(
        adviceText(const Advice(kind: 'rest', amount: 10)),
        'Zostaje ${zl(10)} bez przeznaczenia.',
      );
    });

    test('GEM steps', () {
      expect(
        gemStepText(
          const GemStep(action: 'buy', code: 'AA1', qty: 2.5, valuePln: 1000),
        ),
        'Kup ok. 2,5000 j. AA1 za ok. ${zl(1000)}',
      );
    });

    test('counts, months, amounts', () {
      expect(movementsCount(1), '1 ruch');
      expect(movementsCount(3), '3 ruchy');
      expect(movementsCount(5), '5 ruchów');
      expect(movementsCount(12), '12 ruchów');
      expect(movementsCount(22), '22 ruchy');
      expect(monthName(DateTime(2026, 2)), 'luty 2026');
      expect(monthKeyName('2026-09'), 'wrzesień 2026');
      expect(parseAmount('1 234,50'), 1234.5);
      expect(parseAmount('1234.5 zł'), 1234.5);
      expect(parseAmount('0'), isNull);
      expect(parseAmount('abc'), isNull);
      expect(amountField(1234.5), '1234,50');
      expect(amountField(300), '300');
      expect(amountField(null), '');
      expect(
        movementAmount(
          MoneyMovement(id: 1, at: DateTime(2026), amount: 9.5, kind: 'income'),
        ),
        '+9,50\u00a0zł',
      );
    });
  });
}
