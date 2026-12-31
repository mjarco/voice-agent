import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/finance/domain/finance.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_screen.dart';
import 'package:desk_agent/features/finance/finance_words.dart';

import 'fake_money.dart';

// Made-up numbers. Over 120 days from 1 Sep to 30 Dec 2026 the whole portfolio grows
// by 1 % of its index each 30 days; 1 000 zł is paid into IKE on day 100.
final _start = DateTime(2026, 9);
DateTime _d(int i) => DateTime(2026, 9, 1 + i);

FinanceDay _day(int i, String account, double base) {
  final index = 100 * (1 + 0.01 * i / 30);
  final paid = base + (account != 'IKZE' && i >= 100 ? 1000 : 0);
  final gain = base * (index / 100 - 1);
  return FinanceDay(
    day: _d(i),
    account: account,
    valuePln: paid + gain,
    paidInPln: paid,
    gainPln: gain,
    index: index,
  );
}

FinanceHolding _holding(int i, String code, double price, double fx) =>
    FinanceHolding(
      day: _d(i),
      code: code,
      qty: 10,
      accounts: code == 'ETF' ? const {'IKE': 10} : const {'IKZE': 10},
      price: price,
      fx: fx,
      valuePln: 10 * price * fx,
      costPln: code == 'ETF' ? 4000 : 1000,
      gainPln: 10 * price * fx - (code == 'ETF' ? 4000 : 1000),
    );

FinanceReport _report() => FinanceReport(
  asOf: _d(120),
  start: _start,
  total: const FinanceSummary(
    account: '',
    valuePln: 16400,
    paidInPln: 16000,
    gainPln: 400,
    gainPct: 2.5,
    valueNetPln: 15900,
  ),
  accounts: const [
    FinanceSummary(
      account: 'IKE',
      valuePln: 11300,
      paidInPln: 11000,
      gainPln: 300,
      gainPct: 2.73,
      valueNetPln: 11300,
    ),
    FinanceSummary(
      account: 'IKZE',
      valuePln: 5100,
      paidInPln: 5000,
      gainPln: 100,
      gainPct: 2,
      valueNetPln: 4590,
      payoutTax: 0.1,
    ),
  ],
  totalDays: [for (var i = 0; i <= 120; i++) _day(i, '', 15000)],
  days: [
    for (var i = 0; i <= 120; i++) ...[
      _day(i, 'IKE', 10000),
      _day(i, 'IKZE', 5000),
    ],
  ],
  holdings: [
    for (var i = 0; i <= 120; i++) ...[
      _holding(i, 'ETF', 100 + i / 10, 4 + i / 1200),
      _holding(i, 'GPW', 100 - i / 20, 1),
    ],
  ],
  positions: const [
    FinancePosition(
      account: 'IKE',
      code: 'ETF',
      qty: 10,
      costPln: 4000,
      avgPrice: 100,
      price: 112,
      valuePln: 4928,
      gainPln: 928,
      gainPct: 23.2,
      sharePct: 30,
    ),
  ],
  instruments: const [
    FinanceInstrument(code: 'ETF', name: 'Jakiś ETF', currency: 'EUR'),
    FinanceInstrument(code: 'GPW', name: 'Spółka z GPW'),
  ],
  gold: [
    for (var i = 0; i <= 120; i += 2)
      GoldDay(day: _d(i), plnPerGram: 500 + i.toDouble()),
  ],
);

class FakeFinance implements FinanceRepository {
  FinanceReport Function() next = _report;
  int calls = 0;

  @override
  Future<FinanceReport> report() async {
    calls++;
    return next();
  }
}

class _Configured implements DeskConfigService {
  @override
  Future<DeskConfig> load() async =>
      const DeskConfig(apiBaseUrl: 'http://test/api/v1');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used here');
}

Future<FakeFinance> _pump(WidgetTester tester, {FakeFinance? fake}) async {
  tester.view.physicalSize = const Size(1180, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = fake ?? FakeFinance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        deskConfigServiceProvider.overrideWithValue(_Configured()),
        financeRepositoryProvider.overrideWithValue(repo),
        moneyRepositoryProvider.overrideWithValue(FakeMoney()),
        gemRepositoryProvider.overrideWithValue(FakeGem()),
      ],
      child: const MaterialApp(home: Scaffold(body: FinanceScreen())),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('the accounts since purchase and over the whole range', (
    tester,
  ) async {
    final repo = await _pump(tester);
    expect(repo.calls, 1);
    expect(find.text(zl(16400)), findsOneWidget);
    expect(find.text('Razem · IKE + IKZE'), findsOneWidget);
    expect(find.text('${signedZl(400)} · ${pct(2.5)}'), findsOneWidget);
    // An IKZE's payout tax; an IKE has none.
    expect(find.text('Po 10 % podatku przy wypłacie'), findsOneWidget);
    expect(find.text(zl(4590)), findsOneWidget);
    // 120 days at 1 % a month: +4 %, and the 1 000 paid in is no gain.
    expect(
      find.textContaining(
        'Portfel od 1 wrz 2026 do 30 gru 2026: ',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('wpłaty w okresie ${zl(1000)}', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('${signedZl(600)} · ${pct(4)}'), findsOneWidget);
    expect(find.text('Jakiś ETF'), findsWidgets);
    expect(find.text('Pozycje od zakupu'), findsOneWidget);
    expect(find.text('${pct(23.2)}\n${signedZl(928)}'), findsOneWidget);
    expect(
      find.textContaining('koszt ${zl(4000)} · udział 30,0\u00a0%'),
      findsOneWidget,
    );
    expect(find.text('z 30 gru 2026'), findsOneWidget);
  });

  testWidgets('a month: the charts and tiles change, the summaries stay', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Miesiąc'));
    await tester.pumpAndSettle();
    // From 30 Nov, day 90: 30 days on.
    expect(
      find.textContaining('od 30 lis 2026 do 30 gru 2026', findRichText: true),
      findsOneWidget,
    );
    final p = (1 + 0.01 * 120 / 30) / (1 + 0.01 * 90 / 30);
    expect(
      find.text('${signedZl(150)} · ${pct((p - 1) * 100)}'),
      findsOneWidget,
    );
    // Since purchase does not move.
    expect(find.text('${signedZl(400)} · ${pct(2.5)}'), findsOneWidget);
  });

  testWidgets('an asset is picked from the bars; hovering says the day', (
    tester,
  ) async {
    await _pump(tester);
    // The largest holding first: the ETF.
    expect(find.text('Cena w okresie (EUR)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bar-GPW')));
    await tester.pumpAndSettle();
    expect(find.text('Spółka z GPW'), findsWidgets);
    expect(find.text('Cena w okresie (PLN)'), findsOneWidget);
    expect(find.text('W złotych w okresie'), findsNothing);

    final chart = tester.getRect(find.byKey(const Key('finance-value')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(Offset(chart.right - 10, chart.center.dy));
    await tester.pump();
    expect(find.textContaining(RegExp(r'^\d+ gru 2026$')), findsOneWidget);
    expect(find.text('Wpłacono'), findsWidgets);
    expect(find.text('Zysk od zakupu'), findsWidgets);
  });

  testWidgets('the value chart follows the account picked', (tester) async {
    await _pump(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('finance-account')),
        matching: find.text('IKZE'),
      ),
    );
    await tester.pumpAndSettle();
    final chart = tester.widget<Semantics>(
      find
          .descendant(
            of: find.byKey(const Key('finance-value')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(chart.properties.label, 'Wartość: IKZE, i wpłaty');
  });

  testWidgets('an empty ledger says where purchases are entered', (
    tester,
  ) async {
    final fake = FakeFinance()
      ..next = () => FinanceReport(
        asOf: DateTime(2026, 12, 26),
        start: null,
        total: const FinanceSummary(
          account: '',
          valuePln: 0,
          paidInPln: 0,
          gainPln: 0,
          gainPct: 0,
          valueNetPln: 0,
        ),
      );
    await _pump(tester, fake: fake);
    expect(find.textContaining('Rejestr jest pusty'), findsOneWidget);
  });

  test('Polish numbers', () {
    expect(zl(12345.666), '12\u00a0345,67\u00a0zł');
    expect(signedZl(-12), '−12,00\u00a0zł');
    expect(signedZl(0.001), '0,00\u00a0zł');
    expect(pct(1.25), '+1,25\u00a0%');
    expect(amountTick(125000), '125 tys.');
    expect(amountTick(2500), '2,5 tys.');
    expect(units(30), '30');
    expect(units(1.25), '1,2500');
  });
}
