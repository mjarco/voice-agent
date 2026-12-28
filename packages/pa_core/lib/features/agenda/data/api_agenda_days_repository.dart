import 'dart:convert';

import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/agenda/domain/agenda_days_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';

/// `GET /agenda/days` (ADR-API-162 of personal-agent).
class ApiAgendaDaysRepository implements AgendaDaysRepository {
  ApiAgendaDaysRepository(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<AgendaDays> fetchDays(String from, int days) async {
    final result = await _apiClient.get(
      '/agenda/days',
      queryParameters: {'from': from, 'days': '$days'},
    );
    final body = switch (result) {
      ApiSuccess(body: final body) => body,
      ApiPermanentFailure(message: final msg, statusCode: final code) =>
        throw AgendaException('Server error $code: $msg', statusCode: code),
      ApiTransientFailure(reason: final reason) =>
        throw AgendaException(reason),
      ApiNotConfigured() => throw AgendaException('API not configured'),
    };
    if (body == null) throw AgendaException('Empty response');
    final data = (jsonDecode(body) as Map<String, dynamic>)['data'];
    if (data is! Map<String, dynamic>) {
      throw AgendaException('Missing data envelope');
    }
    return AgendaDays.fromMap(data);
  }
}
