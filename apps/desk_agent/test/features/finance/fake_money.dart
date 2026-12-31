import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/finance/domain/finance.dart';
import 'package:pa_core/features/finance/domain/gem.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_screen.dart';

// Made-up accounts, categories, shops and amounts throughout.

const testAccounts = [
  MoneyAccount(id: 1, name: 'Główne', bank: 'ing', primary: true),
  MoneyAccount(
    id: 2,
    name: 'Skarbonka',
    bank: 'ing',
    kind: 'savings',
    target: 10000,
  ),
  MoneyAccount(
    id: 3,
    name: 'Firma',
    bank: 'other',
    kind: 'external',
    own: false,
    current: 5000,
  ),
];

const testCategories = [
  MoneyCategory(id: 10, name: 'Spożywcze', storeTypes: ['grocery']),
  MoneyCategory(id: 11, name: 'Paliwo', storeTypes: ['fuel']),
  MoneyCategory(id: 12, name: 'Pensja', kind: 'income'),
];

/// A card payment at a fuel station; the place suggests Paliwo.
final fuel = MoneyMovement(
  id: 21,
  at: DateTime.utc(2026, 12, 20, 9, 30),
  day: '2026-12-20',
  amount: 123.45,
  kind: 'expense',
  accountId: 1,
  method: 'karta',
  raw: 'Bank X: 123,45 PLN karta zbliżeniowa',
  suggestion: const MoneySuggestion(
    categoryId: 11,
    place: 'Stacja Y',
    why: 'store-type',
  ),
  clarify: const ['category'],
);

/// An income of unknown account.
final income = MoneyMovement(
  id: 22,
  at: DateTime.utc(2026, 12, 18, 8),
  day: '2026-12-18',
  amount: 3000,
  kind: 'income',
  accountId: 1,
  counterparty: 'Firma',
  method: 'przelew',
  raw: 'Bank X: 3 000,00 PLN z konta Firma',
  clarify: const ['category', 'unknown_to_account:Inne konto'],
);

/// Confirmed already.
final groceries = MoneyMovement(
  id: 23,
  at: DateTime.utc(2026, 12, 15, 17),
  day: '2026-12-15',
  amount: 80,
  kind: 'expense',
  accountId: 1,
  categoryId: 10,
  counterparty: 'Sklep Z',
  state: 'confirmed',
);

/// New, nothing open: the bulk confirm takes it.
final transfer = MoneyMovement(
  id: 24,
  at: DateTime.utc(2026, 12, 10, 12),
  day: '2026-12-10',
  amount: 500,
  kind: 'transfer',
  accountId: 1,
  toAccountId: 2,
);

const testBudget = Budget(
  month: '2026-12',
  income: 3000,
  expenses: 1203.45,
  surplus: 1796.55,
  planned: 900,
  categories: [
    CategoryMonth(
      id: 11,
      name: 'Paliwo',
      plan: 200,
      spent: 250,
      left: -50,
      over: true,
      count: 2,
    ),
    CategoryMonth(
      id: 10,
      name: 'Spożywcze',
      plan: 700,
      spent: 80,
      left: 620,
      count: 1,
    ),
    CategoryMonth(
      id: 12,
      name: 'Pensja',
      kind: 'income',
      spent: 3000,
      count: 1,
    ),
  ],
  uncategorized: 123.45,
  clarify: 2,
  months: [
    MonthTotal(month: '2026-11', income: 2500, expenses: 2000),
    MonthTotal(month: '2026-12', income: 3000, expenses: 1203.45),
  ],
  cushions: [Cushion(accountId: 2, name: 'Skarbonka', target: 10000)],
  allowances: [
    Allowance(account: 'IKE', limit: 20000, paidIn: 5000, left: 15000),
    Allowance(account: 'IKZE', limit: 12000, paidIn: 0, left: 12000),
  ],
  advice: [
    Advice(kind: 'set_balance', account: 'Skarbonka'),
    Advice(kind: 'allowance', account: 'IKE', amount: 1796.55, left: 15000),
  ],
);

class FakeMoney implements MoneyRepository {
  List<MoneyMovement> clarifyList = [fuel, income];
  List<MoneyMovement> all = [fuel, income, groceries, transfer];
  final queries = <MovementsQuery>[];

  /// Set, a write to a movement waits for it.
  Completer<void>? hold;
  final corrected = <(int, Map<String, dynamic>)>[];
  final added = <Map<String, dynamic>>[];
  final removed = <int>[];
  final confirmed = <List<int>>[];
  final plans = <(int, double?)>[];
  final balances = <(int, double)>[];
  final months = <DateTime>[];

  @override
  Future<List<MoneyAccount>> accounts() async => testAccounts;

  @override
  Future<List<MoneyCategory>> categories() async => testCategories;

  @override
  Future<List<MoneyMovement>> movements(MovementsQuery query) async {
    queries.add(query);
    return query.clarify ? clarifyList : all;
  }

  @override
  Future<MoneyMovement> add(MovementEdit edit) async {
    added.add(edit.toPost());
    return MoneyMovement(
      id: 99,
      at: edit.at ?? DateTime(2026),
      amount: edit.amount ?? 0,
      kind: edit.kind ?? 'expense',
    );
  }

  @override
  Future<MoneyMovement> correct(MoneyMovement was, MovementEdit edit) async {
    corrected.add((was.id, edit.toPatch(was)));
    await hold?.future;
    clarifyList = [
      for (final m in clarifyList)
        if (m.id != was.id) m,
    ];
    return was;
  }

  @override
  Future<void> remove(int id) async {
    removed.add(id);
    await hold?.future;
  }

  final joined = <String>[];

  @override
  Future<MoneyMovement> join(int id, int other) async {
    joined.add('$id+$other');
    await hold?.future;
    return MoneyMovement(id: id, at: DateTime(2026), amount: 1);
  }

  @override
  Future<void> split(int id) async {
    joined.add('split $id');
    await hold?.future;
  }

  @override
  Future<int> confirm(List<int> ids) async {
    confirmed.add(ids);
    return ids.length;
  }

  @override
  Future<Budget> budget(DateTime month) async {
    months.add(month);
    return testBudget;
  }

  @override
  Future<MoneyCategory> setPlan(MoneyCategory category, double? plan) async {
    plans.add((category.id, plan));
    return category;
  }

  @override
  Future<MoneyAccount> setBalance(int accountId, double balance) async {
    balances.add((accountId, balance));
    return testAccounts.firstWhere((a) => a.id == accountId);
  }
}

const _rule = GemSettings(
  id: 2,
  candidates: [
    GemAsset(symbol: 'AAA', name: 'Fund A', buy: 'AA1'),
    GemAsset(symbol: 'BBB', name: 'Fund B'),
  ],
  defensive: GemAsset(symbol: 'DDD', name: 'Bonds', buy: 'DD1'),
  benchmark: GemAsset(symbol: 'TTT', name: 'Bills'),
  absoluteOn: 'AAA',
  windowMonths: 12,
  accounts: ['IKE', 'IKZE'],
);

const gemSignal = GemSignal(
  month: '2026-11',
  day: '2026-11-30',
  isFinal: true,
  returns: [
    GemReturn(
      symbol: 'AAA',
      name: 'Fund A',
      from: '2025-11-28',
      to: '2026-11-30',
      returnPct: 8,
    ),
    GemReturn(
      symbol: 'BBB',
      name: 'Fund B',
      from: '2025-11-28',
      to: '2026-11-30',
      returnPct: 10,
    ),
  ],
  defensive: GemReturn(symbol: 'DDD', name: 'Bonds', returnPct: -1),
  benchmark: GemReturn(symbol: 'TTT', name: 'Bills', returnPct: 3.5),
  tested: 'AAA',
  absolute: true,
  pick: 'BBB',
  pickName: 'Fund B',
);

const gemPreview = GemSignal(
  month: '2026-12',
  day: '2026-12-24',
  returns: [
    GemReturn(symbol: 'AAA', name: 'Fund A', returnPct: 9),
    GemReturn(symbol: 'BBB', name: 'Fund B', returnPct: 7),
  ],
  defensive: GemReturn(symbol: 'DDD', name: 'Bonds', returnPct: 0.5),
  benchmark: GemReturn(symbol: 'TTT', name: 'Bills', returnPct: 3.4),
  tested: 'AAA',
  absolute: true,
  pick: 'AAA',
  pickName: 'Fund A',
  buy: 'AA1',
  changed: true,
);

final gemReport = GemReport(
  settings: _rule,
  signal: gemSignal,
  preview: gemPreview,
  nextCheck: '2026-12-31',
  accounts: const [
    GemAccount(
      account: 'IKE',
      valuePln: 10000,
      inPickPln: 0,
      compliant: false,
      steps: [
        GemStep(action: 'sell', code: 'AA1', qty: 4, valuePln: 9000),
        GemStep(action: 'choose', valuePln: 10000),
      ],
    ),
    GemAccount(
      account: 'IKZE',
      valuePln: 2000,
      inPickPln: 1990,
      compliant: true,
    ),
  ],
  history: const [
    gemSignal,
    GemSignal(
      month: '2026-10',
      isFinal: true,
      pick: 'AAA',
      pickName: 'Fund A',
      absolute: true,
    ),
  ],
  backtest: const [
    GemPoint(month: '2026-10', pick: 'AAA', index: 100),
    GemPoint(month: '2026-11', pick: 'BBB', index: 102.5),
  ],
);

class FakeGem implements GemRepository {
  GemReport next = gemReport;
  final saved = <GemSettings>[];

  @override
  Future<GemReport> report() async => next;

  @override
  Future<GemSettings> saveSettings(GemSettings settings) async {
    saved.add(settings);
    return settings;
  }
}

class Configured implements DeskConfigService {
  @override
  Future<DeskConfig> load() async =>
      const DeskConfig(apiBaseUrl: 'http://test/api/v1');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

/// Finanse with fakes, opened on [view].
Future<void> pumpFinance(
  WidgetTester tester, {
  required FinanceView view,
  FinanceRepository? finance,
  FakeMoney? money,
  FakeGem? gem,
}) async {
  tester.view.physicalSize = const Size(1280, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        deskConfigServiceProvider.overrideWithValue(Configured()),
        if (finance != null)
          financeRepositoryProvider.overrideWithValue(finance),
        moneyRepositoryProvider.overrideWithValue(money ?? FakeMoney()),
        gemRepositoryProvider.overrideWithValue(gem ?? FakeGem()),
        financeViewProvider.overrideWith((ref) => view),
        moneyMonthProvider.overrideWith((ref) => DateTime(2026, 12)),
      ],
      child: const MaterialApp(home: Scaffold(body: FinanceScreen())),
    ),
  );
  await tester.pumpAndSettle();
}
