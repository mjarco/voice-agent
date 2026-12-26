import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/finance/data/api_finance_repository.dart';
import 'package:pa_core/features/finance/domain/finance.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient(this.next) : super(baseUrl: 'https://test.com/api/v1');

  ApiResult next;
  final calls = <(String, String)>[];

  @override
  Future<ApiResult> request(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add((method, path));
    return next;
  }
}

// Made-up numbers: two accounts, two instruments, three days.
const _body = '''
{"data":{"as_of":"2026-03-04","start":"2026-03-02",
 "accounts":[{"account":"IKE","value_pln":1100,"paid_in_pln":1000,"gain_pln":100,"gain_pct":10,"value_net_pln":1100,"payout_tax":0,"cash_pln":0},
             {"account":"IKZE","value_pln":500,"paid_in_pln":500,"gain_pln":0,"gain_pct":0,"value_net_pln":450,"payout_tax":0.1,"cash_pln":20}],
 "total":{"account":"","value_pln":1600,"paid_in_pln":1500,"gain_pln":100,"gain_pct":6.67,"value_net_pln":1550,"payout_tax":0,"cash_pln":20},
 "days":[{"day":"2026-03-02","account":"IKE","value_pln":1000,"paid_in_pln":1000,"gain_pln":0,"value_net_pln":1000,"index":100},
         {"day":"2026-03-02","account":"IKZE","value_pln":500,"paid_in_pln":500,"gain_pln":0,"value_net_pln":450,"index":100}],
 "total_days":[{"day":"2026-03-02","account":"","value_pln":1500,"paid_in_pln":1500,"gain_pln":0,"value_net_pln":1450,"index":100},
               {"day":"2026-03-03","account":"","value_pln":1550,"paid_in_pln":1500,"gain_pln":50,"value_net_pln":1500,"index":103.333333},
               {"day":"2026-03-04","account":"","value_pln":1600,"paid_in_pln":1500,"gain_pln":100,"value_net_pln":1550,"index":106.666667}],
 "holdings":[{"day":"2026-03-04","code":"AAA","qty":10,"accounts":{"IKE":10},"price":11,"fx":4,"value_pln":440,"cost_pln":400,"gain_pln":40},
             {"day":"2026-03-04","code":"BBB","qty":2,"accounts":{"IKE":1,"IKZE":1},"price":500,"fx":1,"value_pln":1000,"cost_pln":900,"gain_pln":100}],
 "positions":[{"account":"IKE","code":"AAA","qty":10,"cost_pln":400,"avg_price":10,"avg_fx":4,"price":11,"fx":4,"value_pln":440,"gain_pln":40,"gain_pct":10,"share_pct":27.5}],
 "instruments":[{"code":"AAA","name":"An ETF","isin":"X","market":"Xetra","currency":"EUR","symbol":"AAA.DE","kind":"etf"}],
 "events":[], "gold":[{"day":"2026-03-03","pln_per_g":500.5}], "missing":["fx:USD"], "series":[]}}''';

void main() {
  test('the report: accounts, days, holdings, gold', () async {
    final api = _StubApiClient(const ApiSuccess(body: _body));
    final r = await ApiFinanceRepository(api).report();
    expect(api.calls.single, ('GET', '/finance'));
    expect(r.asOf, DateTime(2026, 3, 4));
    expect(r.start, DateTime(2026, 3, 2));
    expect(r.isEmpty, isFalse);
    expect(r.total.valuePln, 1600);
    expect(r.accounts.last.payoutTax, 0.1);
    expect(r.accounts.last.valueNetPln, 450);
    expect(r.daysOf('IKZE').single.valuePln, 500);
    expect(r.daysOf(null).length, 3);
    expect(r.holdings.last.accounts, {'IKE': 1, 'IKZE': 1});
    expect(r.heldCodes(), ['BBB', 'AAA']);
    expect(r.instrument('AAA').currency, 'EUR');
    expect(r.instrument('BBB').name, 'BBB');
    expect(r.positions.single.sharePct, 27.5);
    expect(r.gold.single.plnPerGram, 500.5);
    expect(r.missing, ['fx:USD']);
  });

  test('an empty ledger has no start', () async {
    final api = _StubApiClient(
      const ApiSuccess(
        body:
            '{"data":{"as_of":"2026-03-04","start":null,'
            '"accounts":[],"total":{"account":""},"days":[],"total_days":[],'
            '"holdings":[],"positions":[],"instruments":[],"events":[],"gold":[]}}',
      ),
    );
    final r = await ApiFinanceRepository(api).report();
    expect(r.isEmpty, isTrue);
    expect(r.heldCodes(), isEmpty);
    expect(r.total.valuePln, 0);
  });

  test('failures say what happened, in Polish', () async {
    Future<String> message(ApiResult result) async {
      try {
        await ApiFinanceRepository(_StubApiClient(result)).report();
      } on FinanceException catch (e) {
        return e.message;
      }
      return 'no error';
    }

    expect(
      await message(const ApiPermanentFailure(statusCode: 404, message: 'x')),
      contains('nie ma jeszcze finansów'),
    );
    expect(
      await message(const ApiPermanentFailure(statusCode: 500, message: 'x')),
      'Błąd serwera 500: x',
    );
    expect(await message(const ApiNotConfigured()), contains('Ustawieniach'));
    expect(
      await message(const ApiSuccess(body: '<html>')),
      contains('czymś innym'),
    );
  });

  group('a range', () {
    final asOf = DateTime(2026, 12, 23);
    final start = DateTime(2025, 12, 26);

    test('months back, the year, and open before the start', () {
      expect(
        FinanceRange.back(asOf, 3, start: start).from,
        DateTime(2026, 9, 23),
      );
      expect(FinanceRange.back(asOf, 0, start: start).from, DateTime(2026));
      expect(FinanceRange.back(asOf, 12, start: start).from, isNull);
      expect(FinanceRange.back(asOf, 0, start: DateTime(2026, 5)).from, isNull);
    });

    test('both ends belong to it', () {
      final r = FinanceRange(
        from: DateTime(2026, 3, 3),
        to: DateTime(2026, 3, 4),
      );
      expect(r.contains(DateTime(2026, 3, 2)), isFalse);
      expect(r.contains(DateTime(2026, 3, 3)), isTrue);
      expect(r.contains(DateTime(2026, 3, 4)), isTrue);
      expect(r.contains(DateTime(2026, 3, 5)), isFalse);
    });

    test(
      'its change is time-weighted; its gain is the gain made in it',
      () async {
        final r = await ApiFinanceRepository(
          _StubApiClient(const ApiSuccess(body: _body)),
        ).report();
        final days = FinanceRange(
          from: DateTime(2026, 3, 3),
        ).of(r.totalDays, (d) => d.day);
        final p = FinancePeriod.of(days)!;
        expect(p.pct, closeTo(3.2258, 1e-3));
        expect(p.pln, 50);
        expect(p.paidIn, 0);
        expect(FinancePeriod.of(const []), isNull);
      },
    );

    test('a price change in its currency and in PLN', () {
      final a = FinanceHolding(
        day: DateTime(2026),
        code: 'A',
        qty: 1,
        price: 10,
        fx: 4,
        valuePln: 40,
        costPln: 40,
        gainPln: 0,
      );
      final b = FinanceHolding(
        day: DateTime(2026, 2),
        code: 'A',
        qty: 1,
        price: 11,
        fx: 4.4,
        valuePln: 48.4,
        costPln: 40,
        gainPln: 8.4,
      );
      expect(priceChangePct(a, b), closeTo(10, 1e-9));
      expect(plnChangePct(a, b), closeTo(21, 1e-9));
    });
  });
}
