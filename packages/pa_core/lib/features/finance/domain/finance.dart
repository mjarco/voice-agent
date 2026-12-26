/// The owner's investment ledger as personal-agent values it (ADR-API-151
/// there): accounts, days, holdings and positions in PLN, keys and numbers
/// only. The words, and what a range means, are the app's.
library;

double _num(Object? v) => v is num ? v.toDouble() : 0;
String _str(Object? v) => v is String ? v : '';

DateTime _day(Object? s) => DateTime.parse(s as String);

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) of) => [
  if (v is List)
    for (final e in v)
      if (e is Map<String, dynamic>) of(e),
];

/// An account (IKE, IKZE) or, with an empty [account], all of them.
class FinanceSummary {
  const FinanceSummary({
    required this.account,
    required this.valuePln,
    required this.paidInPln,
    required this.gainPln,
    required this.gainPct,
    required this.valueNetPln,
    this.payoutTax = 0,
    this.cashPln = 0,
  });

  factory FinanceSummary.fromMap(Map<String, dynamic> m) => FinanceSummary(
    account: _str(m['account']),
    valuePln: _num(m['value_pln']),
    paidInPln: _num(m['paid_in_pln']),
    gainPln: _num(m['gain_pln']),
    gainPct: _num(m['gain_pct']),
    valueNetPln: _num(m['value_net_pln']),
    payoutTax: _num(m['payout_tax']),
    cashPln: _num(m['cash_pln']),
  );

  final String account;
  final double valuePln;

  /// What went in from outside: deposits, and buys cash did not cover.
  final double paidInPln;

  /// Since purchase: value less what was paid in.
  final double gainPln;
  final double gainPct;

  /// After the tax a payout would take ([payoutTax], 0.10 of an IKZE).
  final double valueNetPln;
  final double payoutTax;
  final double cashPln;
}

/// One trading day of an account, or of all of them.
class FinanceDay {
  const FinanceDay({
    required this.day,
    required this.account,
    required this.valuePln,
    required this.paidInPln,
    required this.gainPln,
    required this.index,
  });

  factory FinanceDay.fromMap(Map<String, dynamic> m) => FinanceDay(
    day: _day(m['day']),
    account: _str(m['account']),
    valuePln: _num(m['value_pln']),
    paidInPln: _num(m['paid_in_pln']),
    gainPln: _num(m['gain_pln']),
    index: _num(m['index']),
  );

  final DateTime day;
  final String account;
  final double valuePln;
  final double paidInPln;
  final double gainPln;

  /// Time-weighted, 100 on the first day: money paid in is not growth.
  final double index;
}

/// One instrument on one trading day, all accounts together.
class FinanceHolding {
  const FinanceHolding({
    required this.day,
    required this.code,
    required this.qty,
    required this.price,
    required this.fx,
    required this.valuePln,
    required this.costPln,
    required this.gainPln,
    this.accounts = const {},
  });

  factory FinanceHolding.fromMap(Map<String, dynamic> m) => FinanceHolding(
    day: _day(m['day']),
    code: _str(m['code']),
    qty: _num(m['qty']),
    accounts: {
      if (m['accounts'] case final Map<String, dynamic> a)
        for (final e in a.entries)
          if (e.value is num) e.key: (e.value as num).toDouble(),
    },
    price: _num(m['price']),
    fx: _num(m['fx']),
    valuePln: _num(m['value_pln']),
    costPln: _num(m['cost_pln']),
    gainPln: _num(m['gain_pln']),
  );

  final DateTime day;
  final String code;
  final double qty;
  final Map<String, double> accounts;

  /// In the instrument's currency; [fx] turns it into PLN (1 for PLN).
  final double price;
  final double fx;
  final double valuePln;
  final double costPln;
  final double gainPln;
}

/// What an account holds of an instrument now, against what it cost.
class FinancePosition {
  const FinancePosition({
    required this.account,
    required this.code,
    required this.qty,
    required this.costPln,
    required this.avgPrice,
    required this.price,
    required this.valuePln,
    required this.gainPln,
    required this.gainPct,
    required this.sharePct,
  });

  factory FinancePosition.fromMap(Map<String, dynamic> m) => FinancePosition(
    account: _str(m['account']),
    code: _str(m['code']),
    qty: _num(m['qty']),
    costPln: _num(m['cost_pln']),
    avgPrice: _num(m['avg_price']),
    price: _num(m['price']),
    valuePln: _num(m['value_pln']),
    gainPln: _num(m['gain_pln']),
    gainPct: _num(m['gain_pct']),
    sharePct: _num(m['share_pct']),
  );

  final String account;
  final String code;
  final double qty;
  final double costPln;
  final double avgPrice;
  final double price;
  final double valuePln;
  final double gainPln;
  final double gainPct;

  /// Of the whole portfolio's value.
  final double sharePct;
}

class FinanceInstrument {
  const FinanceInstrument({
    required this.code,
    required this.name,
    this.currency = 'PLN',
    this.market = '',
    this.isin = '',
  });

  factory FinanceInstrument.fromMap(Map<String, dynamic> m) =>
      FinanceInstrument(
        code: _str(m['code']),
        name: _str(m['name']),
        currency: _str(m['currency']),
        market: _str(m['market']),
        isin: _str(m['isin']),
      );

  final String code;
  final String name;
  final String currency;
  final String market;
  final String isin;
}

/// NBP's price of 1 g of gold, fineness 1000.
class GoldDay {
  const GoldDay({required this.day, required this.plnPerGram});

  factory GoldDay.fromMap(Map<String, dynamic> m) =>
      GoldDay(day: _day(m['day']), plnPerGram: _num(m['pln_per_g']));

  final DateTime day;
  final double plnPerGram;
}

/// `GET /finance`. Days come oldest first.
class FinanceReport {
  const FinanceReport({
    required this.asOf,
    required this.start,
    required this.total,
    this.accounts = const [],
    this.days = const [],
    this.totalDays = const [],
    this.holdings = const [],
    this.positions = const [],
    this.instruments = const [],
    this.gold = const [],
    this.missing = const [],
  });

  factory FinanceReport.fromMap(Map<String, dynamic> m) => FinanceReport(
    asOf: _day(m['as_of']),
    start: m['start'] is String ? _day(m['start']) : null,
    total: m['total'] is Map<String, dynamic>
        ? FinanceSummary.fromMap(m['total'] as Map<String, dynamic>)
        : const FinanceSummary(
            account: '',
            valuePln: 0,
            paidInPln: 0,
            gainPln: 0,
            gainPct: 0,
            valueNetPln: 0,
          ),
    accounts: _list(m['accounts'], FinanceSummary.fromMap),
    days: _list(m['days'], FinanceDay.fromMap),
    totalDays: _list(m['total_days'], FinanceDay.fromMap),
    holdings: _list(m['holdings'], FinanceHolding.fromMap),
    positions: _list(m['positions'], FinancePosition.fromMap),
    instruments: _list(m['instruments'], FinanceInstrument.fromMap),
    gold: _list(m['gold'], GoldDay.fromMap),
    missing: [
      if (m['missing'] is List)
        for (final s in m['missing'] as List)
          if (s is String) s,
    ],
  );

  /// The last day with a close or an event, never after today.
  final DateTime asOf;

  /// The first event's day; null with an empty ledger.
  final DateTime? start;
  final FinanceSummary total;
  final List<FinanceSummary> accounts;
  final List<FinanceDay> days;
  final List<FinanceDay> totalDays;
  final List<FinanceHolding> holdings;
  final List<FinancePosition> positions;
  final List<FinanceInstrument> instruments;
  final List<GoldDay> gold;

  /// Price series PA has not got yet.
  final List<String> missing;

  bool get isEmpty => start == null;

  FinanceInstrument instrument(String code) => instruments.firstWhere(
    (i) => i.code == code,
    orElse: () => FinanceInstrument(code: code, name: code),
  );

  /// The days of [account], or of the whole portfolio when it is null.
  List<FinanceDay> daysOf(String? account) => account == null
      ? totalDays
      : [
          for (final d in days)
            if (d.account == account) d,
        ];

  /// The codes held on the last day, the largest value first.
  List<String> heldCodes() {
    if (holdings.isEmpty) return const [];
    final last = holdings.last.day;
    final now = [
      for (final h in holdings)
        if (h.day == last) h,
    ]..sort((a, b) => b.valuePln.compareTo(a.valuePln));
    return [for (final h in now) h.code];
  }

  List<FinanceHolding> holdingsOf(String code) => [
    for (final h in holdings)
      if (h.code == code) h,
  ];
}

/// The days a view looks at: both ends included, null for open.
class FinanceRange {
  const FinanceRange({this.from, this.to});

  /// [months] back from [asOf], or from the 1st of January with 0; open
  /// when that is before [start].
  factory FinanceRange.back(DateTime asOf, int months, {DateTime? start}) {
    final from = months == 0
        ? DateTime(asOf.year)
        : DateTime(asOf.year, asOf.month - months, asOf.day);
    return FinanceRange(
      from: start != null && !from.isAfter(start) ? null : from,
    );
  }

  final DateTime? from;
  final DateTime? to;

  bool contains(DateTime d) =>
      (from == null || !d.isBefore(from!)) && (to == null || !d.isAfter(to!));

  List<T> of<T>(List<T> rows, DateTime Function(T) day) => [
    for (final r in rows)
      if (contains(day(r))) r,
  ];

  @override
  bool operator ==(Object other) =>
      other is FinanceRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// How the days of a range moved: [pct] time-weighted, [pln] the gain made.
class FinancePeriod {
  const FinancePeriod(this.first, this.last);

  /// Null when the range holds no trading day.
  static FinancePeriod? of(List<FinanceDay> days) =>
      days.isEmpty ? null : FinancePeriod(days.first, days.last);

  final FinanceDay first;
  final FinanceDay last;

  double get pct => (last.index / first.index - 1) * 100;
  double get pln => last.gainPln - first.gainPln;
  double get paidIn => last.paidInPln - first.paidInPln;

  /// [d]'s change against the range's first day, in %.
  double pctAt(FinanceDay d) => (d.index / first.index - 1) * 100;
}

/// An instrument's change between two holdings: its price in its currency,
/// and in PLN, the exchange rate included.
double priceChangePct(FinanceHolding a, FinanceHolding b) =>
    (b.price / a.price - 1) * 100;
double plnChangePct(FinanceHolding a, FinanceHolding b) =>
    (b.price * b.fx / (a.price * a.fx) - 1) * 100;

class FinanceException implements Exception {
  FinanceException(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class FinanceRepository {
  Future<FinanceReport> report();
}
