import 'dart:convert';

import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/nature_port.dart';

/// `ApiClient`-backed [NaturePort].
class ApiNature implements NaturePort {
  ApiNature(this._api);

  final ApiClient _api;

  @override
  Future<Nature?> say(
    NatureSubject subject,
    String id, {
    String? kind,
    String? importance,
    Map<String, String>? details,
  }) async => Nature.tryFromMap(
    _data(
      await _api.patch(
        '/${subject.path}/$id/nature',
        data: {
          'kind': ?kind,
          'importance': ?importance,
          'details': ?details,
        },
      ),
    ),
  );

  @override
  Future<NatureWords> words() async {
    final data = _data(await _api.get('/kinds'));
    if (data is! Map<String, dynamic>) {
      throw NatureException('Missing data envelope');
    }
    return NatureWords.fromMap(data);
  }

  dynamic _data(ApiResult result) {
    switch (result) {
      case ApiSuccess(body: final body):
        return _json(body)?['data'];
      case ApiPermanentFailure(
        statusCode: final code,
        message: final message,
        body: final body,
      ):
        final error = _json(body)?['error'];
        final own = error is Map<String, dynamic> ? error['message'] : null;
        throw NatureException(
          own is String && own.isNotEmpty ? own : message,
          // A route PA does not have answers without PA's error envelope.
          unsupported: (code == 404 || code == 405) && error == null,
        );
      case ApiTransientFailure(reason: final reason):
        throw NatureException(reason, unreachable: true);
      case ApiNotConfigured():
        throw NatureException('Brak adresu personal-agent');
    }
  }

  static Map<String, dynamic>? _json(String? body) {
    if (body == null || body.isEmpty) return null;
    try {
      final json = jsonDecode(body);
      return json is Map<String, dynamic> ? json : null;
    } on FormatException {
      return null;
    }
  }
}
