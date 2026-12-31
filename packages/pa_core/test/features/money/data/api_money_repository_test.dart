import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/money/data/api_money_repository.dart';
import 'package:pa_core/features/money/domain/money.dart';

class _StubApiClient extends ApiClient {
  _StubApiClient(this.next) : super(baseUrl: 'https://test.com/api/v1');

  ApiResult next;
  final calls =
      <(String, String, Map<String, dynamic>?, Map<String, dynamic>?)>[];

  @override
  Future<ApiResult> request(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    calls.add((method, path, data, queryParameters));
    return next;
  }
}

// Made-up accounts, shops and amounts.
const _movement =
    '{"id":7,"at":"2026-03-04T10:15:00Z","day":"2026-03-04","amount":42.5,'
    '"currency":"PLN","kind":"expense","account_id":1,"to_account_id":null,'
    '"counterparty":"","category_id":null,"note":"","method":"karta",'
    '"source":"notification","notice_ids":["n1"],"raw":"Bank: 42,50 PLN karta",'
    '"state":"new","doubts":[],'
    '"suggestion":{"category_id":3,"place_id":"p-1","place":"Stacja","why":"store-type"},'
    '"hints":{"bank":"x","kind":"expense","account":"","to_account":"","card":"","counterparty":""},'
    '"created_at":"2026-03-04T10:16:00Z","updated_at":"2026-03-04T10:16:00Z",'
    '"clarify":["category","unknown_account:Konto X"]}';

const _budget =
    '{"data":{"month":"2026-03","income":5000,"expenses":1200.5,"surplus":3799.5,"planned":1500,'
    '"categories":[{"id":3,"name":"Paliwo","kind":"expense","plan":200,"spent":250,"left":-50,"over":true,"count":3},'
    '{"id":4,"name":"Inne","kind":"expense","plan":null,"spent":10,"left":null,"over":false,"count":1},'
    '{"id":9,"name":"Pensja","kind":"income","plan":null,"spent":5000,"left":null,"over":false,"count":1}],'
    '"uncategorized":40.5,"unknown":0,"clarify":2,'
    '"months":[{"month":"2026-02","income":4000,"expenses":3000},{"month":"2026-03","income":5000,"expenses":1200.5}],'
    '"cushions":[{"account_id":2,"name":"Poduszka","current":null,"target":10000,"short":null,"fill_pct":null}],'
    '"allowances":[{"account":"IKE","limit":20000,"paid_in":5000,"left":15000}],'
    '"advice":[{"kind":"set_balance","account":"Poduszka","amount":0},'
    '{"kind":"allowance","account":"IKE","amount":3799.5,"left":15000}]}}';

void main() {
  test('a movement: its suggestion and what is open', () async {
    final api = _StubApiClient(const ApiSuccess(body: '{"data":[$_movement]}'));
    final list = await ApiMoneyRepository(
      api,
    ).movements(const MovementsQuery(clarify: true));
    final (method, path, _, query) = api.calls.single;
    expect(method, 'GET');
    expect(path, '/money/movements');
    expect(query, {'clarify': '1', 'limit': '2000'});
    final m = list.single;
    expect(m.id, 7);
    expect(m.amount, 42.5);
    expect(m.at, DateTime.utc(2026, 3, 4, 10, 15));
    expect(m.accountId, 1);
    expect(m.toAccountId, isNull);
    expect(m.categoryId, isNull);
    expect(m.suggestion!.place, 'Stacja');
    expect(m.categoryOrSuggested, 3);
    expect(m.clarify, ['category', 'unknown_account:Konto X']);
    expect(m.confirmable, isFalse);
  });

  test('a month of one account', () {
    final q = MovementsQuery.month(
      DateTime(2026, 2, 17),
      accountId: 4,
      state: 'new',
    );
    expect(q.toQuery(), {
      'from': '2026-02-01',
      'to': '2026-02-28',
      'account': '4',
      'state': 'new',
      'limit': '2000',
    });
    expect(
      q,
      MovementsQuery.month(DateTime(2026, 2), accountId: 4, state: 'new'),
    );
    expect(monthDays(DateTime(2028, 2)), ('2028-02-01', '2028-02-29'));
    expect(monthDays(DateTime(2026, 12)), ('2026-12-01', '2026-12-31'));
    expect(parseMonth('2026-07'), DateTime(2026, 7));
    expect(parseMonth('july'), isNull);
  });

  test('only new movements with nothing open are confirmed in bulk', () {
    MoneyMovement m(int id, String state, String kind, List<String> open) =>
        MoneyMovement(
          id: id,
          at: DateTime(2026),
          amount: 1,
          state: state,
          kind: kind,
          clarify: open,
        );
    expect(
      confirmableIds([
        m(1, 'new', 'expense', const []),
        m(2, 'new', 'expense', const ['category']),
        m(3, 'confirmed', 'expense', const []),
        m(4, 'new', 'unknown', const []),
        m(5, 'new', 'transfer', const []),
      ]),
      [1, 5],
    );
  });

  test('a correction sends what the form says and clears what it emptied', () {
    final was = MoneyMovement(
      id: 9,
      at: DateTime.utc(2026, 3, 1),
      amount: 100,
      kind: 'expense',
      accountId: 1,
      categoryId: 3,
    );
    expect(
      const MovementEdit(
        kind: 'expense',
        accountId: 1,
        categoryId: 5,
        counterparty: 'Sklep',
        note: '',
        remember: true,
      ).toPatch(was),
      {
        'kind': 'expense',
        'account_id': 1,
        'category_id': 5,
        'counterparty': 'Sklep',
        'note': '',
        'remember': true,
      },
    );
    // Made a transfer: its category goes, its other side comes.
    expect(
      const MovementEdit(
        kind: 'transfer',
        accountId: 1,
        toAccountId: 2,
        remember: true,
      ).toPatch(was),
      {
        'kind': 'transfer',
        'account_id': 1,
        'to_account_id': 2,
        'clear': ['category_id'],
      },
    );
    // No category: cleared, nothing to remember.
    expect(
      const MovementEdit(
        kind: 'expense',
        accountId: 1,
        remember: true,
      ).toPatch(was),
      {
        'kind': 'expense',
        'account_id': 1,
        'clear': ['category_id'],
      },
    );
    expect(const MovementEdit(duplicate: true).toPatch(was), {
      'state': 'duplicate',
    });
  });

  test('a typed movement', () async {
    final api = _StubApiClient(
      const ApiSuccess(body: '{"data":$_movement}', statusCode: 201),
    );
    await ApiMoneyRepository(api).add(
      MovementEdit(
        at: DateTime.utc(2026, 3, 2, 12),
        amount: 12.5,
        kind: 'income',
        accountId: 1,
        categoryId: 9,
        counterparty: '',
        note: 'zwrot',
      ),
    );
    final (method, path, data, _) = api.calls.single;
    expect(method, 'POST');
    expect(path, '/money/movements');
    expect(data, {
      'at': '2026-03-02T12:00:00.000Z',
      'amount': 12.5,
      'currency': 'PLN',
      'kind': 'income',
      'account_id': 1,
      'category_id': 9,
      'note': 'zwrot',
    });
  });

  test('PATCH, DELETE and confirm go to their paths', () async {
    final api = _StubApiClient(const ApiSuccess(body: '{"data":$_movement}'));
    final repo = ApiMoneyRepository(api);
    final was = MoneyMovement(id: 7, at: DateTime(2026), amount: 1);
    await repo.correct(was, const MovementEdit(duplicate: true));
    expect(api.calls.last.$1, 'PATCH');
    expect(api.calls.last.$2, '/money/movements/7');
    api.next = const ApiSuccess(body: '{"data":{"id":7,"deleted":true}}');
    await repo.remove(7);
    expect(api.calls.last.$1, 'DELETE');
    expect(api.calls.last.$2, '/money/movements/7');
    api.next = const ApiSuccess(body: '{"data":{"confirmed":2}}');
    expect(await repo.confirm([1, 2]), 2);
    expect(api.calls.last.$2, '/money/movements/confirm');
    expect(api.calls.last.$3, {
      'ids': [1, 2],
    });
    final before = api.calls.length;
    expect(await repo.confirm(const []), 0);
    expect(api.calls.length, before);
  });

  test('the budget: categories, cushion, allowances, advice', () async {
    final api = _StubApiClient(const ApiSuccess(body: _budget));
    final b = await ApiMoneyRepository(api).budget(DateTime(2026, 3, 15));
    expect(api.calls.single.$4, {'month': '2026-03'});
    expect(b.surplus, 3799.5);
    expect(b.categoriesOf('expense').map((c) => c.name), ['Paliwo', 'Inne']);
    expect(b.categoriesOf('income').single.spent, 5000);
    final fuel = b.categories.first;
    expect(fuel.over, isTrue);
    expect(fuel.left, -50);
    expect(fuel.usedPct, 125);
    expect(b.categories[1].plan, isNull);
    expect(b.categories[1].usedPct, 0);
    expect(b.uncategorized, 40.5);
    expect(b.clarify, 2);
    expect(b.months.map((m) => m.month), ['2026-02', '2026-03']);
    expect(b.cushions.single.current, isNull);
    expect(b.cushions.single.target, 10000);
    expect(b.allowances.single.usedPct, 25);
    expect(b.advice.map((a) => a.kind), ['set_balance', 'allowance']);
    expect(b.advice.last.left, 15000);
  });

  test('a plan and a balance are PUT', () async {
    final api = _StubApiClient(
      const ApiSuccess(
        body:
            '{"data":{"id":3,"name":"Paliwo","kind":"expense","plan":300,"store_types":["fuel"],"archived":false}}',
      ),
    );
    final repo = ApiMoneyRepository(api);
    const fuel = MoneyCategory(
      id: 3,
      name: 'Paliwo',
      plan: 200,
      storeTypes: ['fuel'],
    );
    final saved = await repo.setPlan(fuel, 300);
    expect(saved.plan, 300);
    expect(api.calls.last.$1, 'PUT');
    expect(api.calls.last.$2, '/money/categories/3');
    expect(api.calls.last.$3, {
      'name': 'Paliwo',
      'kind': 'expense',
      'plan': 300,
      'store_types': ['fuel'],
      'archived': false,
    });
    api.next = const ApiSuccess(
      body:
          '{"data":{"id":2,"name":"Poduszka","bank":"other","kind":"savings","currency":"PLN","own":true,'
          '"primary":false,"aliases":[],"cards":[],"balance":1500,"balance_at":"2026-03-04T10:00:00Z",'
          '"target":10000,"archived":false,"current":1500}}',
    );
    final a = await repo.setBalance(2, 1500);
    expect(api.calls.last.$2, '/money/accounts/2/balance');
    expect(api.calls.last.$3, {'balance': 1500});
    expect(a.current, 1500);
    expect(a.target, 10000);
  });

  test('accounts and categories', () async {
    final api = _StubApiClient(
      const ApiSuccess(
        body:
            '{"data":[{"id":1,"name":"Główne","bank":"ing","kind":"current","currency":"PLN","own":true,'
            '"primary":true,"aliases":["Główne konto"],"cards":["0000"],"balance":null,"balance_at":null,'
            '"target":null,"archived":false,"current":null}]}',
      ),
    );
    final repo = ApiMoneyRepository(api);
    final a = (await repo.accounts()).single;
    expect(a.primary, isTrue);
    expect(a.cards, ['0000']);
    expect(a.current, isNull);
    api.next = const ApiSuccess(
      body:
          '{"data":[{"id":9,"name":"Pensja","kind":"income","plan":null,"store_types":[],"archived":false}]}',
    );
    final c = (await repo.categories()).single;
    expect(c.kind, 'income');
    expect(api.calls.last.$2, '/money/categories');
  });

  test(
    'a refusal says why; an older personal-agent says it has no budget',
    () async {
      final api = _StubApiClient(
        const ApiPermanentFailure(
          statusCode: 400,
          message: 'Bad Request',
          body:
              '{"error":{"code":"invalid_request","message":"kind: give it first"}}',
        ),
      );
      final repo = ApiMoneyRepository(api);
      final was = MoneyMovement(id: 1, at: DateTime(2026), amount: 1);
      expect(
        () => repo.correct(was, const MovementEdit()),
        throwsA(
          isA<MoneyException>().having(
            (e) => e.message,
            'message',
            'kind: give it first',
          ),
        ),
      );
      api.next = const ApiPermanentFailure(
        statusCode: 404,
        message: 'Not Found',
      );
      expect(
        () => repo.budget(DateTime(2026)),
        throwsA(
          isA<MoneyException>().having(
            (e) => e.message,
            'message',
            contains('nie ma jeszcze budżetu'),
          ),
        ),
      );
      // A movement gone is the server's word, not a missing route.
      api.next = const ApiPermanentFailure(
        statusCode: 404,
        message: 'Not Found',
        body:
            '{"error":{"code":"not_found","message":"movement 1: not found"}}',
      );
      expect(
        () => repo.remove(1),
        throwsA(
          isA<MoneyException>().having(
            (e) => e.message,
            'message',
            'movement 1: not found',
          ),
        ),
      );
    },
  );

  test('two halves joined, taken apart, and an account taught', () async {
    final api = _StubApiClient(
      const ApiSuccess(
        body: '{"data":{"id":7,"amount":1,"kind":"transfer","pair":8}}',
      ),
    );
    final repo = ApiMoneyRepository(api);
    final m = await repo.join(8, 7);
    expect((m.id, m.kind, m.pair), (7, 'transfer', 8));
    expect(api.calls.last.$1, 'POST');
    expect(api.calls.last.$2, '/money/movements/8/join');
    expect(api.calls.last.$3, {'with': 7});
    await repo.split(7);
    expect(api.calls.last.$1, 'DELETE');
    expect(api.calls.last.$2, '/money/movements/7/join');
    await repo.correct(m, const MovementEdit(accountId: 1, rememberAccount: true));
    expect(api.calls.last.$3, {'account_id': 1, 'remember_account': true});
  });
}
