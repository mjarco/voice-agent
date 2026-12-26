/// GEM, the monthly momentum rule over the governed accounts, as
/// personal-agent reads it (ADR-API-154 there). Keys and numbers only.
library;

double _num(Object? v) => v is num ? v.toDouble() : 0;
String _str(Object? v) => v is String ? v : '';

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) of) => [
  if (v is List)
    for (final e in v)
      if (e is Map<String, dynamic>) of(e),
];

Map<String, dynamic> _obj(Object? v) =>
    v is Map<String, dynamic> ? v : const {};

/// A fund the signal reads ([symbol], US-listed) and the instrument the
/// accounts hold for it ([buy], empty while not chosen).
class GemAsset {
  const GemAsset({required this.symbol, this.name = '', this.buy = ''});

  factory GemAsset.fromMap(Map<String, dynamic> m) => GemAsset(
    symbol: _str(m['symbol']),
    name: _str(m['name']),
    buy: _str(m['buy']),
  );

  final String symbol;
  final String name;
  final String buy;

  Map<String, dynamic> toMap() => {'symbol': symbol, 'name': name, 'buy': buy};

  GemAsset withBuy(String buy) =>
      GemAsset(symbol: symbol, name: name, buy: buy);

  String get label => name.isEmpty ? symbol : '$name ($symbol)';
}

class GemSettings {
  const GemSettings({
    this.id = 0,
    this.candidates = const [],
    this.defensive = const GemAsset(symbol: ''),
    this.benchmark = const GemAsset(symbol: ''),
    this.absoluteOn = '',
    this.windowMonths = 12,
    this.accounts = const [],
  });

  factory GemSettings.fromMap(Map<String, dynamic> m) => GemSettings(
    id: (m['id'] as num?)?.toInt() ?? 0,
    candidates: _list(m['candidates'], GemAsset.fromMap),
    defensive: GemAsset.fromMap(_obj(m['defensive'])),
    benchmark: GemAsset.fromMap(_obj(m['benchmark'])),
    absoluteOn: _str(m['absolute_on']),
    windowMonths: (m['window_months'] as num?)?.toInt() ?? 12,
    accounts: [
      if (m['accounts'] is List)
        for (final a in m['accounts'] as List)
          if (a is String) a,
    ],
  );

  final int id;
  final List<GemAsset> candidates;
  final GemAsset defensive;
  final GemAsset benchmark;

  /// The candidate tested against the benchmark; empty for the strongest.
  final String absoluteOn;
  final int windowMonths;
  final List<String> accounts;

  /// The body of `PUT /finance/gem/settings` (id and created_at ignored).
  Map<String, dynamic> toMap() => {
    'candidates': [for (final c in candidates) c.toMap()],
    'defensive': defensive.toMap(),
    'benchmark': benchmark.toMap(),
    'absolute_on': absoluteOn,
    'window_months': windowMonths,
    'accounts': accounts,
  };

  GemSettings copyWith({
    List<GemAsset>? candidates,
    GemAsset? defensive,
    GemAsset? benchmark,
    String? absoluteOn,
    int? windowMonths,
    List<String>? accounts,
  }) => GemSettings(
    id: id,
    candidates: candidates ?? this.candidates,
    defensive: defensive ?? this.defensive,
    benchmark: benchmark ?? this.benchmark,
    absoluteOn: absoluteOn ?? this.absoluteOn,
    windowMonths: windowMonths ?? this.windowMonths,
    accounts: accounts ?? this.accounts,
  );

  /// The name of a symbol of the rule, or the symbol.
  String nameOf(String symbol) {
    for (final a in [...candidates, defensive, benchmark]) {
      if (a.symbol == symbol && a.name.isNotEmpty) return a.name;
    }
    return symbol;
  }
}

/// A fund's change over the window, adjusted closes in USD.
class GemReturn {
  const GemReturn({
    required this.symbol,
    this.name = '',
    this.from = '',
    this.to = '',
    this.returnPct = 0,
  });

  factory GemReturn.fromMap(Map<String, dynamic> m) => GemReturn(
    symbol: _str(m['symbol']),
    name: _str(m['name']),
    from: _str(m['from']),
    to: _str(m['to']),
    returnPct: _num(m['return_pct']),
  );

  final String symbol;
  final String name;

  /// The closes the window starts and ends at, YYYY-MM-DD.
  final String from;
  final String to;
  final double returnPct;
}

/// One month read by the rule. [isFinal] is true once the month is over; the
/// signal then holds for the next one.
class GemSignal {
  const GemSignal({
    required this.month,
    this.day = '',
    this.isFinal = false,
    this.returns = const [],
    this.defensive = const GemReturn(symbol: ''),
    this.benchmark = const GemReturn(symbol: ''),
    this.tested = '',
    this.absolute = false,
    this.pick = '',
    this.pickName = '',
    this.buy = '',
    this.changed = false,
  });

  factory GemSignal.fromMap(Map<String, dynamic> m) => GemSignal(
    month: _str(m['month']),
    day: _str(m['day']),
    isFinal: m['final'] == true,
    returns: _list(m['returns'], GemReturn.fromMap),
    defensive: GemReturn.fromMap(_obj(m['defensive'])),
    benchmark: GemReturn.fromMap(_obj(m['benchmark'])),
    tested: _str(m['tested']),
    absolute: m['absolute'] == true,
    pick: _str(m['pick']),
    pickName: _str(m['pick_name']),
    buy: _str(m['buy']),
    changed: m['changed'] == true,
  );

  /// YYYY-MM.
  final String month;

  /// The close it was read at.
  final String day;
  final bool isFinal;

  /// The candidates, in the settings' order.
  final List<GemReturn> returns;
  final GemReturn defensive;
  final GemReturn benchmark;

  /// The symbol tested against the benchmark, and whether it beat it.
  final String tested;
  final bool absolute;

  /// The symbol to hold, and the instrument the accounts hold for it.
  final String pick;
  final String pickName;
  final String buy;

  /// The pick differs from the month before.
  final bool changed;

  /// Whether the pick is the defensive fund (the absolute test failed).
  bool get defensivePick => pick.isNotEmpty && pick == defensive.symbol;

  /// The tested candidate's return, null when it is not among [returns].
  double? get testedReturn {
    for (final r in returns) {
      if (r.symbol == tested) return r.returnPct;
    }
    return null;
  }
}

/// What to do in a governed account: `sell` all of [code], `buy` about
/// [qty] of the pick's instrument for [valuePln], or `choose` when the pick
/// has no instrument yet.
class GemStep {
  const GemStep({
    required this.action,
    this.code = '',
    this.qty = 0,
    this.valuePln = 0,
  });

  factory GemStep.fromMap(Map<String, dynamic> m) => GemStep(
    action: _str(m['action']),
    code: _str(m['code']),
    qty: _num(m['qty']),
    valuePln: _num(m['value_pln']),
  );

  final String action;
  final String code;
  final double qty;
  final double valuePln;
}

class GemAccount {
  const GemAccount({
    required this.account,
    this.valuePln = 0,
    this.inPickPln = 0,
    this.cashPln = 0,
    this.compliant = false,
    this.steps = const [],
  });

  factory GemAccount.fromMap(Map<String, dynamic> m) => GemAccount(
    account: _str(m['account']),
    valuePln: _num(m['value_pln']),
    inPickPln: _num(m['in_pick_pln']),
    cashPln: _num(m['cash_pln']),
    compliant: m['compliant'] == true,
    steps: _list(m['steps'], GemStep.fromMap),
  );

  final String account;
  final double valuePln;
  final double inPickPln;
  final double cashPln;

  /// Under 2 % of the account outside the pick.
  final bool compliant;
  final List<GemStep> steps;

  /// The share held in the pick, in %.
  double get inPickPct => valuePln > 0 ? inPickPln / valuePln * 100 : 0;
}

/// Growth of 100 holding each month's pick over the next month.
class GemPoint {
  const GemPoint({required this.month, this.pick = '', this.index = 100});

  factory GemPoint.fromMap(Map<String, dynamic> m) => GemPoint(
    month: _str(m['month']),
    pick: _str(m['pick']),
    index: _num(m['index']),
  );

  final String month;
  final String pick;
  final double index;
}

/// `GET /finance/gem`.
class GemReport {
  const GemReport({
    required this.settings,
    this.isDefault = false,
    this.signal,
    this.preview,
    this.nextCheck = '',
    this.accounts = const [],
    this.history = const [],
    this.backtest = const [],
    this.missing = const [],
  });

  factory GemReport.fromMap(Map<String, dynamic> m) => GemReport(
    settings: GemSettings.fromMap(_obj(m['settings'])),
    isDefault: m['default'] == true,
    signal: m['signal'] is Map<String, dynamic>
        ? GemSignal.fromMap(m['signal'] as Map<String, dynamic>)
        : null,
    preview: m['preview'] is Map<String, dynamic>
        ? GemSignal.fromMap(m['preview'] as Map<String, dynamic>)
        : null,
    nextCheck: _str(m['next_check']),
    accounts: _list(m['accounts'], GemAccount.fromMap),
    history: _list(m['history'], GemSignal.fromMap),
    backtest: _list(m['backtest'], GemPoint.fromMap),
    missing: [
      if (m['missing'] is List)
        for (final s in m['missing'] as List)
          if (s is String) s,
    ],
  );

  final GemSettings settings;

  /// No rule was saved: the classic one.
  final bool isDefault;

  /// The last final signal; null before the first.
  final GemSignal? signal;

  /// The current month read at the last close; may change.
  final GemSignal? preview;

  /// The last weekday of this month, YYYY-MM-DD.
  final String nextCheck;
  final List<GemAccount> accounts;

  /// Final signals, newest first.
  final List<GemSignal> history;
  final List<GemPoint> backtest;

  /// Symbols PA has no closes of yet.
  final List<String> missing;

  /// The preview points elsewhere than the signal in force.
  bool get previewDiffers =>
      preview != null &&
      signal != null &&
      preview!.pick.isNotEmpty &&
      preview!.pick != signal!.pick;
}

abstract class GemRepository {
  Future<GemReport> report();
  Future<GemSettings> saveSettings(GemSettings settings);
}
