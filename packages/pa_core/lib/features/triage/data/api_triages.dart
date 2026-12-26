import 'dart:convert';

import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/triage_port.dart';

/// `ApiClient`-backed [TriagePort] over personal-agent's `/triages`.
class ApiTriages implements TriagePort {
  ApiTriages(this._api);

  final ApiClient _api;

  @override
  Future<List<Triage>> open() async {
    final data = _data(
      await _api.get('/triages', queryParameters: {'state': 'open'}),
    );
    if (data is! List) throw TriageException('Missing data envelope');
    return data.whereType<Map<String, dynamic>>().map(Triage.fromMap).toList();
  }

  @override
  Future<Triage> talk(String id) async {
    final data = _data(
      await _api.postJson('/triages/$id/talk', data: const {}),
    );
    if (data is! Map<String, dynamic>) {
      throw TriageException('Missing data envelope');
    }
    return Triage.fromMap(data);
  }

  @override
  Future<void> postpone(
    String id, {
    required TriageReason reason,
    required String text,
    required DateTime until,
  }) async {
    _data(
      await _api.postJson(
        '/triages/$id/postpone',
        data: {
          'reason': reason.wire,
          if (text.trim().isNotEmpty) 'text': text.trim(),
          'until': _day(until),
          'source': 'phone',
        },
      ),
    );
  }

  @override
  Future<void> moved(String id, String text) async {
    _data(
      await _api.postJson(
        '/triages/$id/moved',
        data: {'text': text, 'source': 'phone'},
      ),
    );
  }

  @override
  Future<void> letGo(String id, String text) async {
    _data(
      await _api.postJson(
        '/triages/$id/let_go',
        data: {
          if (text.trim().isNotEmpty) 'text': text.trim(),
          'source': 'phone',
        },
      ),
    );
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  dynamic _data(ApiResult result) {
    switch (result) {
      case ApiSuccess(body: final body):
        if (body == null) throw TriageException('Empty response');
        final json = jsonDecode(body);
        if (json is! Map<String, dynamic>) {
          throw TriageException('Missing data envelope');
        }
        return json['data'];
      case ApiPermanentFailure(
        statusCode: final code,
        message: final message,
        body: final body,
      ):
        final error = _errorOf(body);
        final text = error?['message'];
        throw TriageException(
          text is String && text.isNotEmpty ? text : message,
          closed: code == 409 || error?['code'] == 'triage_closed',
          unsupported: (code == 404 || code == 405) && error == null,
        );
      case ApiTransientFailure(reason: final reason):
        throw TriageException(reason);
      case ApiNotConfigured():
        throw TriageException('Brak adresu personal-agent');
    }
  }

  static Map<String, dynamic>? _errorOf(String? body) {
    if (body == null || body.isEmpty) return null;
    try {
      final json = jsonDecode(body);
      final error = json is Map<String, dynamic> ? json['error'] : null;
      return error is Map<String, dynamic> ? error : null;
    } on FormatException {
      return null;
    }
  }
}
