import 'dart:convert';

import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/metrics/domain/metrics.dart';

/// `GET /metrics`, `GET /metrics/days/{day}` and the mutes.
class ApiMetricsRepository implements MetricsRepository {
  ApiMetricsRepository(this._api);

  final ApiClient _api;

  Map<String, dynamic> _data(ApiResult r) {
    final body = switch (r) {
      ApiSuccess(:final body) => body,
      // A personal-agent from before the metrics has no such path.
      ApiPermanentFailure(statusCode: 404) => throw MetricsException(
        'Ten serwer personal-agent nie ma jeszcze wykresów.',
      ),
      ApiPermanentFailure(:final statusCode, :final message) =>
        throw MetricsException('Błąd serwera $statusCode: $message'),
      ApiTransientFailure(:final reason) => throw MetricsException(reason),
      ApiNotConfigured() => throw MetricsException(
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
    throw MetricsException('Serwer odpowiedział czymś innym niż wykresy.');
  }

  @override
  Future<MetricsReport> report(int days) async => MetricsReport.fromMap(
    _data(await _api.get('/metrics', queryParameters: {'days': days})),
  );

  @override
  Future<MetricsDay> day(DateTime day) async {
    String two(int n) => n.toString().padLeft(2, '0');
    final key = '${day.year}-${two(day.month)}-${two(day.day)}';
    return MetricsDay.fromMap(_data(await _api.get('/metrics/days/$key')));
  }

  @override
  Future<void> setMuted(String subject, {required bool muted}) async {
    _data(
      await _api.request(
        muted ? 'PUT' : 'DELETE',
        '/metrics/mutes/${Uri.encodeComponent(subject)}',
      ),
    );
  }
}
