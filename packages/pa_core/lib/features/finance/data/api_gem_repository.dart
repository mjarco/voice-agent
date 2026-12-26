import 'dart:convert';

import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/finance/domain/finance.dart';
import 'package:pa_core/features/finance/domain/gem.dart';

/// `GET /finance/gem` and `PUT /finance/gem/settings` (ADR-API-154 of
/// personal-agent).
class ApiGemRepository implements GemRepository {
  ApiGemRepository(this._api);

  final ApiClient _api;

  Map<String, dynamic> _data(ApiResult r) {
    final body = switch (r) {
      ApiSuccess(:final body) => body,
      ApiPermanentFailure(statusCode: 404) => throw FinanceException(
        'Ten serwer personal-agent nie ma jeszcze GEM.',
      ),
      ApiPermanentFailure(:final statusCode, :final message, :final body) =>
        throw FinanceException(
          _message(body) ?? 'Błąd serwera $statusCode: $message',
        ),
      ApiTransientFailure(:final reason) => throw FinanceException(reason),
      ApiNotConfigured() => throw FinanceException(
        'Ustaw adres serwera w Ustawieniach',
      ),
    };
    try {
      final json = jsonDecode(body ?? '');
      final data = json is Map<String, dynamic> ? json['data'] : null;
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      // Said below.
    }
    throw FinanceException('Serwer odpowiedział czymś innym niż GEM.');
  }

  static String? _message(String? body) {
    if (body == null) return null;
    try {
      final json = jsonDecode(body);
      final err = json is Map<String, dynamic> ? json['error'] : null;
      return err is Map<String, dynamic> ? err['message'] as String? : null;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<GemReport> report() async =>
      GemReport.fromMap(_data(await _api.get('/finance/gem')));

  @override
  Future<GemSettings> saveSettings(GemSettings settings) async =>
      GemSettings.fromMap(
        _data(
          await _api.request(
            'PUT',
            '/finance/gem/settings',
            data: settings.toMap(),
          ),
        ),
      );
}
