import 'dart:convert';

import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/finance/domain/finance.dart';

/// `GET /finance`: the ledger valued day by day.
class ApiFinanceRepository implements FinanceRepository {
  ApiFinanceRepository(this._api);

  final ApiClient _api;

  @override
  Future<FinanceReport> report() async {
    final body = switch (await _api.get('/finance')) {
      ApiSuccess(:final body) => body,
      // A personal-agent from before the ledger has no such path.
      ApiPermanentFailure(statusCode: 404) => throw FinanceException(
        'Ten serwer personal-agent nie ma jeszcze finansów.',
      ),
      ApiPermanentFailure(:final statusCode, :final message) =>
        throw FinanceException('Błąd serwera $statusCode: $message'),
      ApiTransientFailure(:final reason) => throw FinanceException(reason),
      ApiNotConfigured() => throw FinanceException(
        'Ustaw adres serwera w Ustawieniach',
      ),
    };
    try {
      final json = jsonDecode(body ?? '');
      final data = json is Map<String, dynamic> ? json['data'] : null;
      if (data is Map<String, dynamic>) return FinanceReport.fromMap(data);
    } on FormatException {
      // Said below.
    } on TypeError {
      // Said below.
    }
    throw FinanceException('Serwer odpowiedział czymś innym niż finanse.');
  }
}
