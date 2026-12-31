/// The owner's household ledger as personal-agent keeps it (ADR-API-155
/// there): accounts, categories, movements read from the bank's
/// notifications, and the month's budget. Keys and numbers only; the words
/// are the app's.
library;

double _num(Object? v) => v is num ? v.toDouble() : 0;
double? _numOrNull(Object? v) => v is num ? v.toDouble() : null;
int? _intOrNull(Object? v) => v is num ? v.toInt() : null;
String _str(Object? v) => v is String ? v : '';
bool _bool(Object? v) => v == true;
DateTime? _time(Object? v) => v is String ? DateTime.tryParse(v) : null;

List<String> _strings(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is String) e,
];

List<T> _list<T>(Object? v, T Function(Map<String, dynamic>) of) => [
  if (v is List)
    for (final e in v)
      if (e is Map<String, dynamic>) of(e),
];

/// "2026-12".
String monthKey(DateTime m) =>
    '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}';

/// "2026-12-05".
String dayKey(DateTime d) =>
    '${monthKey(d)}-${d.day.toString().padLeft(2, '0')}';

/// The first and the last day of [m]'s month, both included.
(String, String) monthDays(DateTime m) => (
  dayKey(DateTime(m.year, m.month)),
  dayKey(DateTime(m.year, m.month + 1, 0)),
);

/// "2026-12" → the 1st of December 2026; null for anything else.
DateTime? parseMonth(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(s);
  if (m == null) return null;
  return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!));
}

class MoneyAccount {
  const MoneyAccount({
    required this.id,
    required this.name,
    this.bank = 'other',
    this.kind = 'current',
    this.currency = 'PLN',
    this.own = true,
    this.primary = false,
    this.aliases = const [],
    this.cards = const [],
    this.balance,
    this.balanceAt,
    this.target,
    this.archived = false,
    this.current,
  });

  factory MoneyAccount.fromMap(Map<String, dynamic> m) => MoneyAccount(
    id: _intOrNull(m['id']) ?? 0,
    name: _str(m['name']),
    bank: _str(m['bank']),
    kind: _str(m['kind']),
    currency: _str(m['currency']),
    own: _bool(m['own']),
    primary: _bool(m['primary']),
    aliases: _strings(m['aliases']),
    cards: _strings(m['cards']),
    balance: _numOrNull(m['balance']),
    balanceAt: _time(m['balance_at']),
    target: _numOrNull(m['target']),
    archived: _bool(m['archived']),
    current: _numOrNull(m['current']),
  );

  final int id;
  final String name;

  /// ing, millennium, revolut, cash, other.
  final String bank;

  /// current, savings, cash, external.
  final String kind;
  final String currency;

  /// False for an account outside the household: money from it is income.
  final bool own;
  final bool primary;
  final List<String> aliases;
  final List<String> cards;

  /// The balance the owner set, at [balanceAt].
  final double? balance;
  final DateTime? balanceAt;

  /// A cushion's goal.
  final double? target;
  final bool archived;

  /// [balance] moved by the movements since; null without one.
  final double? current;
}

class MoneyCategory {
  const MoneyCategory({
    required this.id,
    required this.name,
    this.kind = 'expense',
    this.plan,
    this.storeTypes = const [],
    this.archived = false,
  });

  factory MoneyCategory.fromMap(Map<String, dynamic> m) => MoneyCategory(
    id: _intOrNull(m['id']) ?? 0,
    name: _str(m['name']),
    kind: _str(m['kind']),
    plan: _numOrNull(m['plan']),
    storeTypes: _strings(m['store_types']),
    archived: _bool(m['archived']),
  );

  final int id;
  final String name;

  /// expense or income.
  final String kind;

  /// The month's budget; null for tracking only.
  final double? plan;
  final List<String> storeTypes;
  final bool archived;

  /// The whole category for `PUT /money/categories/{id}`, with [plan].
  Map<String, dynamic> toMapWithPlan(double? plan) => {
    'name': name,
    'kind': kind,
    'plan': plan,
    'store_types': storeTypes,
    'archived': archived,
  };
}

/// The place the phone was at when it was paid, and the category it
/// suggests.
class MoneySuggestion {
  const MoneySuggestion({
    this.categoryId,
    this.placeId = '',
    this.place = '',
    this.why = '',
  });

  factory MoneySuggestion.fromMap(Map<String, dynamic> m) => MoneySuggestion(
    categoryId: _intOrNull(m['category_id']),
    placeId: _str(m['place_id']),
    place: _str(m['place']),
    why: _str(m['why']),
  );

  final int? categoryId;
  final String placeId;
  final String place;

  /// place-rule, store-type, place.
  final String why;
}

class MoneyMovement {
  const MoneyMovement({
    required this.id,
    required this.at,
    required this.amount,
    this.day = '',
    this.currency = 'PLN',
    this.kind = 'expense',
    this.accountId,
    this.toAccountId,
    this.counterparty = '',
    this.categoryId,
    this.note = '',
    this.method = '',
    this.source = 'notification',
    this.raw = '',
    this.state = 'new',
    this.doubts = const [],
    this.suggestion,
    this.clarify = const [],
    this.pair,
    this.joinedTo,
  });

  factory MoneyMovement.fromMap(Map<String, dynamic> m) => MoneyMovement(
    id: _intOrNull(m['id']) ?? 0,
    at: _time(m['at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    day: _str(m['day']),
    amount: _num(m['amount']),
    currency: _str(m['currency']),
    kind: _str(m['kind']),
    accountId: _intOrNull(m['account_id']),
    toAccountId: _intOrNull(m['to_account_id']),
    counterparty: _str(m['counterparty']),
    categoryId: _intOrNull(m['category_id']),
    note: _str(m['note']),
    method: _str(m['method']),
    source: _str(m['source']),
    raw: _str(m['raw']),
    state: _str(m['state']),
    doubts: _strings(m['doubts']),
    suggestion: m['suggestion'] is Map<String, dynamic>
        ? MoneySuggestion.fromMap(m['suggestion'] as Map<String, dynamic>)
        : null,
    clarify: _strings(m['clarify']),
    pair: _intOrNull(m['pair']),
    joinedTo: _intOrNull(m['joined_to']),
  );

  final int id;
  final DateTime at;

  /// The local day, as personal-agent counts it.
  final String day;

  /// Always more than zero; [kind] gives the direction.
  final double amount;
  final String currency;

  /// expense, income, transfer, unknown.
  final String kind;

  /// The account money left (expense, transfer) or came into (income).
  final int? accountId;

  /// A transfer's other side.
  final int? toAccountId;
  final String counterparty;
  final int? categoryId;
  final String note;
  final String method;

  /// notification or manual.
  final String source;

  /// What the notifications said, kept through every correction.
  final String raw;

  /// new, confirmed, duplicate.
  final String state;
  final List<String> doubts;
  final MoneySuggestion? suggestion;

  /// What the owner has to settle: `kind`, `category`, `account`,
  /// `to_account`, `format`, `unknown_account:<name>`,
  /// `unknown_to_account:<name>`, `unknown_card:<four digits>`.
  final List<String> clarify;

  /// The other half this one may be an own transfer with (ADR-API-166).
  final int? pair;

  /// The own transfer this half was joined to.
  final int? joinedTo;

  bool get isNew => state == 'new';

  /// New, nothing open and its kind known: "Potwierdź" takes it as it is.
  bool get confirmable => isNew && clarify.isEmpty && kind != 'unknown';

  /// The category to start the form with: its own, else the suggested.
  int? get categoryOrSuggested => categoryId ?? suggestion?.categoryId;
}

/// The movements a bulk "Potwierdź" takes: new, nothing open, kind known.
List<int> confirmableIds(Iterable<MoneyMovement> movements) => [
  for (final m in movements)
    if (m.confirmable) m.id,
];

/// A correction (PATCH) or a typed movement (POST): what the form says. A
/// field left null is not sent; an id field cleared that the movement had
/// goes into `clear`.
class MovementEdit {
  const MovementEdit({
    this.at,
    this.amount,
    this.kind,
    this.accountId,
    this.toAccountId,
    this.categoryId,
    this.counterparty,
    this.note,
    this.duplicate = false,
    this.remember = false,
    this.rememberAccount = false,
  });

  final DateTime? at;
  final double? amount;
  final String? kind;
  final int? accountId;
  final int? toAccountId;
  final int? categoryId;
  final String? counterparty;
  final String? note;

  /// Mark it a duplicate instead of confirming it.
  final bool duplicate;

  /// Make a rule of its category: for the counterparty, or without one for
  /// the place of its suggestion.
  final bool remember;

  /// Give the picked account the card or the name its notification said.
  final bool rememberAccount;

  /// The body of `PATCH /money/movements/{id}` for [was].
  Map<String, dynamic> toPatch(MoneyMovement was) {
    final k = kind ?? was.kind;
    final transfer = k == 'transfer';
    // Only the form's whole say (it always gives the kind) empties a field.
    final clear = <String>[
      if (kind != null) ...[
        if (accountId == null && was.accountId != null) 'account_id',
        if ((toAccountId == null || !transfer) && was.toAccountId != null)
          'to_account_id',
        if ((categoryId == null || transfer) && was.categoryId != null)
          'category_id',
      ],
    ];
    return {
      if (at != null) 'at': at!.toUtc().toIso8601String(),
      'amount': ?amount,
      'kind': ?kind,
      'account_id': ?accountId,
      if (transfer) 'to_account_id': ?toAccountId,
      if (!transfer) 'category_id': ?categoryId,
      'counterparty': ?counterparty,
      'note': ?note,
      if (duplicate) 'state': 'duplicate',
      if (remember && categoryId != null && !transfer) 'remember': true,
      if (rememberAccount) 'remember_account': true,
      if (clear.isNotEmpty) 'clear': clear,
    };
  }

  /// The body of `POST /money/movements`.
  Map<String, dynamic> toPost() => {
    if (at != null) 'at': at!.toUtc().toIso8601String(),
    'amount': ?amount,
    'currency': 'PLN',
    'kind': ?kind,
    'account_id': ?accountId,
    if (kind == 'transfer') 'to_account_id': ?toAccountId,
    if (kind != 'transfer') 'category_id': ?categoryId,
    if (counterparty?.isNotEmpty ?? false) 'counterparty': counterparty,
    if (note?.isNotEmpty ?? false) 'note': note,
    if (remember && categoryId != null && kind != 'transfer') 'remember': true,
  };
}

/// What the movements list asks for.
class MovementsQuery {
  const MovementsQuery({
    this.from,
    this.to,
    this.accountId,
    this.state,
    this.clarify = false,
    this.limit = 2000,
  });

  /// The days of [month], with the other filters.
  factory MovementsQuery.month(
    DateTime month, {
    int? accountId,
    String? state,
  }) {
    final (from, to) = monthDays(month);
    return MovementsQuery(
      from: from,
      to: to,
      accountId: accountId,
      state: state,
    );
  }

  final String? from;
  final String? to;
  final int? accountId;
  final String? state;
  final bool clarify;
  final int limit;

  Map<String, dynamic> toQuery() => {
    'from': ?from,
    'to': ?to,
    if (accountId != null) 'account': '$accountId',
    'state': ?state,
    if (clarify) 'clarify': '1',
    'limit': '$limit',
  };

  @override
  bool operator ==(Object other) =>
      other is MovementsQuery &&
      other.from == from &&
      other.to == to &&
      other.accountId == accountId &&
      other.state == state &&
      other.clarify == clarify &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(from, to, accountId, state, clarify, limit);
}

/// A category in the month.
class CategoryMonth {
  const CategoryMonth({
    required this.id,
    required this.name,
    this.kind = 'expense',
    this.plan,
    this.spent = 0,
    this.left,
    this.over = false,
    this.count = 0,
  });

  factory CategoryMonth.fromMap(Map<String, dynamic> m) => CategoryMonth(
    id: _intOrNull(m['id']) ?? 0,
    name: _str(m['name']),
    kind: _str(m['kind']),
    plan: _numOrNull(m['plan']),
    spent: _num(m['spent']),
    left: _numOrNull(m['left']),
    over: _bool(m['over']),
    count: _intOrNull(m['count']) ?? 0,
  );

  final int id;
  final String name;
  final String kind;
  final double? plan;

  /// Or earned, for an income category.
  final double spent;

  /// plan − spent; null without a plan.
  final double? left;
  final bool over;
  final int count;

  /// Of the plan, 0 without one.
  double get usedPct => (plan ?? 0) > 0 ? spent / plan! * 100 : 0;
}

class MonthTotal {
  const MonthTotal({required this.month, this.income = 0, this.expenses = 0});

  factory MonthTotal.fromMap(Map<String, dynamic> m) => MonthTotal(
    month: _str(m['month']),
    income: _num(m['income']),
    expenses: _num(m['expenses']),
  );

  /// YYYY-MM.
  final String month;
  final double income;
  final double expenses;
}

/// A savings account with a target.
class Cushion {
  const Cushion({
    required this.accountId,
    required this.name,
    required this.target,
    this.current,
    this.short,
    this.fillPct,
  });

  factory Cushion.fromMap(Map<String, dynamic> m) => Cushion(
    accountId: _intOrNull(m['account_id']) ?? 0,
    name: _str(m['name']),
    current: _numOrNull(m['current']),
    target: _num(m['target']),
    short: _numOrNull(m['short']),
    fillPct: _numOrNull(m['fill_pct']),
  );

  final int accountId;
  final String name;

  /// Null until a balance is set.
  final double? current;
  final double target;

  /// What is missing; 0 when full.
  final double? short;

  /// 0–100 and over.
  final double? fillPct;
}

/// The year's limit of an IKE or an IKZE against what was paid in.
class Allowance {
  const Allowance({
    required this.account,
    required this.limit,
    this.paidIn = 0,
    this.left = 0,
  });

  factory Allowance.fromMap(Map<String, dynamic> m) => Allowance(
    account: _str(m['account']),
    limit: _num(m['limit']),
    paidIn: _num(m['paid_in']),
    left: _num(m['left']),
  );

  final String account;
  final double limit;
  final double paidIn;
  final double left;

  double get usedPct => limit > 0 ? paidIn / limit * 100 : 0;
}

/// Where the surplus goes, as a key: `set_balance`, `deficit`, `cushion`,
/// `allowance`, `rest`.
class Advice {
  const Advice({
    required this.kind,
    this.account = '',
    this.amount = 0,
    this.left = 0,
  });

  factory Advice.fromMap(Map<String, dynamic> m) => Advice(
    kind: _str(m['kind']),
    account: _str(m['account']),
    amount: _num(m['amount']),
    left: _num(m['left']),
  );

  final String kind;
  final String account;
  final double amount;
  final double left;
}

/// `GET /money/budget`.
class Budget {
  const Budget({
    required this.month,
    this.income = 0,
    this.expenses = 0,
    this.surplus = 0,
    this.planned = 0,
    this.categories = const [],
    this.uncategorized = 0,
    this.unknown = 0,
    this.clarify = 0,
    this.months = const [],
    this.cushions = const [],
    this.allowances = const [],
    this.advice = const [],
  });

  factory Budget.fromMap(Map<String, dynamic> m) => Budget(
    month: _str(m['month']),
    income: _num(m['income']),
    expenses: _num(m['expenses']),
    surplus: _num(m['surplus']),
    planned: _num(m['planned']),
    categories: _list(m['categories'], CategoryMonth.fromMap),
    uncategorized: _num(m['uncategorized']),
    unknown: _num(m['unknown']),
    clarify: _intOrNull(m['clarify']) ?? 0,
    months: _list(m['months'], MonthTotal.fromMap),
    cushions: _list(m['cushions'], Cushion.fromMap),
    allowances: _list(m['allowances'], Allowance.fromMap),
    advice: _list(m['advice'], Advice.fromMap),
  );

  /// YYYY-MM.
  final String month;
  final double income;
  final double expenses;
  final double surplus;

  /// The plans of the expense categories.
  final double planned;
  final List<CategoryMonth> categories;

  /// Expenses without a category.
  final double uncategorized;

  /// Movements of unknown kind.
  final double unknown;

  /// Movements of the month to settle.
  final int clarify;

  /// The twelve months up to [month], oldest first.
  final List<MonthTotal> months;
  final List<Cushion> cushions;
  final List<Allowance> allowances;
  final List<Advice> advice;

  List<CategoryMonth> categoriesOf(String kind) => [
    for (final c in categories)
      if (c.kind == kind) c,
  ];
}

class MoneyException implements Exception {
  MoneyException(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class MoneyRepository {
  Future<List<MoneyAccount>> accounts();
  Future<List<MoneyCategory>> categories();
  Future<List<MoneyMovement>> movements(MovementsQuery query);
  Future<MoneyMovement> add(MovementEdit edit);
  Future<MoneyMovement> correct(MoneyMovement was, MovementEdit edit);
  Future<void> remove(int id);

  /// Makes one own transfer of [id] and its other half (ADR-API-166); gives
  /// the transfer, which [split] takes apart again.
  Future<MoneyMovement> join(int id, int other);
  Future<void> split(int id);

  /// Confirms the new ones as they are; how many were.
  Future<int> confirm(List<int> ids);
  Future<Budget> budget(DateTime month);
  Future<MoneyCategory> setPlan(MoneyCategory category, double? plan);
  Future<MoneyAccount> setBalance(int accountId, double balance);
}
