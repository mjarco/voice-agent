import 'dart:convert';

import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/progress_port.dart';

/// `ApiClient`-backed [ProgressPort]. A sentence is sent with
/// `source: phone`, as the other writes of both apps.
class ApiProgress implements ProgressPort {
  ApiProgress(this._api);

  static const _source = 'phone';

  final ApiClient _api;

  @override
  Future<ProgressEntry?> sayOnCommitment(String routineId, String text) async {
    final data = _data(
      await _api.postJson(
        '/routines/$routineId/progress',
        data: {'text': text, 'source': _source},
      ),
    );
    if (data is! Map<String, dynamic>) {
      throw ProgressException('Missing data envelope');
    }
    return ProgressEntry.tryFromMap(data['entry']);
  }

  @override
  Future<String> sayOnMatter(String matterId, String text) async {
    final data = _data(
      await _api.postJson(
        '/matters/$matterId/entries',
        data: {'text': text, 'source': _source},
      ),
    );
    final id = data is Map<String, dynamic> ? data['id'] : null;
    return id is String ? id : '';
  }

  @override
  Future<void> undoOnCommitment(String routineId, String entryId) async =>
      _check(await _api.delete('/routines/$routineId/progress/$entryId'));

  @override
  Future<void> undoOnMatter(String matterId, String entryId) async =>
      _check(await _api.delete('/matters/$matterId/entries/$entryId'));

  @override
  Future<List<ProgressEntry>> history(String routineId) async => _list(
    await _api.get('/routines/$routineId/progress'),
  ).map(ProgressEntry.tryFromMap).nonNulls.toList();

  @override
  Future<List<MovedRow>> moved({int days = 7}) async => _list(
    await _api.get('/activity/moved', queryParameters: {'days': '$days'}),
  ).map(MovedRow.tryFromMap).nonNulls.toList();

  List<dynamic> _list(ApiResult result) {
    final data = _data(result);
    if (data is! List) throw ProgressException('Missing data envelope');
    return data;
  }

  dynamic _data(ApiResult result) {
    _check(result);
    final json = _json((result as ApiSuccess).body);
    if (json == null) throw ProgressException('Missing data envelope');
    return json['data'];
  }

  void _check(ApiResult result) {
    switch (result) {
      case ApiSuccess():
        return;
      case ApiPermanentFailure(
        statusCode: final code,
        message: final message,
        body: final body,
      ):
        final error = _json(body)?['error'];
        final own = error is Map<String, dynamic> ? error['message'] : null;
        throw ProgressException(
          own is String && own.isNotEmpty ? own : message,
          // A route PA does not have answers without PA's error envelope.
          unsupported: (code == 404 || code == 405) && error == null,
        );
      case ApiTransientFailure(reason: final reason):
        throw ProgressException(reason);
      case ApiNotConfigured():
        throw ProgressException('Brak adresu personal-agent');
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
