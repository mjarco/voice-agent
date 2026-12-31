import 'dart:convert';

import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/money/domain/money.dart';

/// `/money/…`: the household ledger (ADR-API-155 of personal-agent).
class ApiMoneyRepository implements MoneyRepository {
  ApiMoneyRepository(this._api);

  final ApiClient _api;

  Object? _data(ApiResult r) {
    final body = switch (r) {
      ApiSuccess(:final body) => body,
      // A personal-agent from before the ledger has no such path.
      ApiPermanentFailure(statusCode: 404, :final body)
          when _code(body) == null =>
        throw MoneyException(
          'Ten serwer personal-agent nie ma jeszcze budżetu.',
        ),
      ApiPermanentFailure(:final statusCode, :final message, :final body) =>
        throw MoneyException(
          _message(body) ?? 'Błąd serwera $statusCode: $message',
        ),
      ApiTransientFailure(:final reason) => throw MoneyException(reason),
      ApiNotConfigured() => throw MoneyException(
        'Ustaw adres serwera w Ustawieniach',
      ),
    };
    try {
      final json = jsonDecode(body ?? '');
      if (json is Map<String, dynamic>) return json['data'];
    } on FormatException {
      // Said below.
    }
    throw MoneyException('Serwer odpowiedział czymś innym niż budżet.');
  }

  static Map<String, dynamic>? _error(String? body) {
    if (body == null) return null;
    try {
      final json = jsonDecode(body);
      final err = json is Map<String, dynamic> ? json['error'] : null;
      return err is Map<String, dynamic> ? err : null;
    } on FormatException {
      return null;
    }
  }

  static String? _code(String? body) => _error(body)?['code'] as String?;
  static String? _message(String? body) => _error(body)?['message'] as String?;

  Map<String, dynamic> _map(Object? data, String what) {
    if (data is Map<String, dynamic>) return data;
    throw MoneyException('Serwer nie odesłał $what.');
  }

  List<Map<String, dynamic>> _rows(Object? data) => [
    if (data is List)
      for (final e in data)
        if (e is Map<String, dynamic>) e,
  ];

  @override
  Future<List<MoneyAccount>> accounts() async => [
    for (final m in _rows(_data(await _api.get('/money/accounts'))))
      MoneyAccount.fromMap(m),
  ];

  @override
  Future<List<MoneyCategory>> categories() async => [
    for (final m in _rows(_data(await _api.get('/money/categories'))))
      MoneyCategory.fromMap(m),
  ];

  @override
  Future<List<MoneyMovement>> movements(MovementsQuery query) async => [
    for (final m in _rows(
      _data(
        await _api.get('/money/movements', queryParameters: query.toQuery()),
      ),
    ))
      MoneyMovement.fromMap(m),
  ];

  @override
  Future<MoneyMovement> add(MovementEdit edit) async => MoneyMovement.fromMap(
    _map(
      _data(await _api.postJson('/money/movements', data: edit.toPost())),
      'ruchu',
    ),
  );

  @override
  Future<MoneyMovement> correct(MoneyMovement was, MovementEdit edit) async =>
      MoneyMovement.fromMap(
        _map(
          _data(
            await _api.patch(
              '/money/movements/${was.id}',
              data: edit.toPatch(was),
            ),
          ),
          'ruchu',
        ),
      );

  @override
  Future<void> remove(int id) async =>
      _data(await _api.delete('/money/movements/$id'));

  @override
  Future<MoneyMovement> join(int id, int other) async => MoneyMovement.fromMap(
    _map(
      _data(
        await _api.postJson('/money/movements/$id/join', data: {'with': other}),
      ),
      'przelewu',
    ),
  );

  @override
  Future<void> split(int id) async =>
      _data(await _api.delete('/money/movements/$id/join'));

  @override
  Future<int> confirm(List<int> ids) async {
    if (ids.isEmpty) return 0;
    var n = 0;
    // 1–500 a request.
    for (var i = 0; i < ids.length; i += 500) {
      final part = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final data = _map(
        _data(
          await _api.postJson('/money/movements/confirm', data: {'ids': part}),
        ),
        'potwierdzenia',
      );
      n += (data['confirmed'] as num?)?.toInt() ?? 0;
    }
    return n;
  }

  @override
  Future<Budget> budget(DateTime month) async => Budget.fromMap(
    _map(
      _data(
        await _api.get(
          '/money/budget',
          queryParameters: {'month': monthKey(month)},
        ),
      ),
      'budżetu',
    ),
  );

  @override
  Future<MoneyCategory> setPlan(MoneyCategory category, double? plan) async =>
      MoneyCategory.fromMap(
        _map(
          _data(
            await _api.request(
              'PUT',
              '/money/categories/${category.id}',
              data: category.toMapWithPlan(plan),
            ),
          ),
          'kategorii',
        ),
      );

  @override
  Future<MoneyAccount> setBalance(int accountId, double balance) async =>
      MoneyAccount.fromMap(
        _map(
          _data(
            await _api.request(
              'PUT',
              '/money/accounts/$accountId/balance',
              data: {'balance': balance},
            ),
          ),
          'konta',
        ),
      );
}
