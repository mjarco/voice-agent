import 'dart:convert';

import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/needs_port.dart';

/// `ApiClient`-backed [NeedsPort].
class ApiNeeds implements NeedsPort {
  ApiNeeds(this._api);

  final ApiClient _api;

  static const _path = '/needs';

  String _of(NeedSubjectKind kind, String id) =>
      '$_path/${kind.name}/${Uri.encodeComponent(id)}';

  @override
  Future<NeedBoard> of(NeedSubjectKind kind, String id) async =>
      _board(await _api.get(_of(kind, id)));

  @override
  Future<NeedBoard> add(
    NeedSubjectKind kind,
    String id,
    String text, {
    NeedState? state,
  }) async => _board(
    await _api.postJson(
      _of(kind, id),
      data: {'text': text, 'state': ?state?.name},
    ),
  );

  @override
  Future<NeedBoard> edit(
    String needId, {
    String? text,
    NeedState? state,
    bool? front,
  }) async => _board(
    await _api.patch(
      '$_path/$needId',
      data: {'text': ?text, 'state': ?state?.name, 'front': ?front},
    ),
  );

  @override
  Future<NeedBoard> remove(String needId) async =>
      _board(await _api.delete('$_path/$needId'));

  @override
  Future<NeedBoard> setBuying(
    NeedSubjectKind kind,
    String id, {
    required bool on,
  }) async {
    final path = '${_of(kind, id)}/buying';
    return _board(on ? await _api.request('PUT', path) : await _api.delete(path));
  }

  @override
  Future<List<NeedBoard>> background() async {
    final data = _data(await _api.get(_path));
    if (data is! List) throw NeedsException('Niezrozumiała odpowiedź');
    return [for (final e in data) _parse(e)];
  }

  @override
  Future<void> settleName(
    String need,
    String thing, {
    required bool same,
  }) async => _data(
    await _api.request(
      'PUT',
      '/home/names',
      data: {'need': need, 'thing': thing, 'same': same},
    ),
  );

  @override
  Future<void> ranOut(String thing) async => _data(
    await _api.patch('/home/things', data: {'thing': thing, 'ran_out': true}),
  );

  @override
  Future<void> undoRanOut(String thing) async => _data(
    await _api.patch('/home/things', data: {'thing': thing, 'ran_out': false}),
  );

  @override
  Future<void> setLife(String thing, {required int? days}) async => _data(
    await _api.patch(
      '/home/things',
      data: {'thing': thing, if (days == null) 'lasting': true else 'days': days},
    ),
  );

  @override
  Future<List<HomeThing>> homeThings() async {
    final data = _data(await _api.get('/home/things'));
    if (data is! List) throw NeedsException('Niezrozumiała odpowiedź');
    return HomeThing.listFrom(data);
  }

  @override
  Future<void> have(String thing) async =>
      _data(await _api.postJson('/home/things', data: {'thing': thing}));

  @override
  Future<void> forgetThing(String thing) async => _data(
    await _api.delete('/home/things?thing=${Uri.encodeQueryComponent(thing)}'),
  );

  NeedBoard _board(ApiResult result) => _parse(_data(result));

  static NeedBoard _parse(Object? data) {
    try {
      return NeedBoard.fromMap(data! as Map<String, dynamic>);
    } on Object {
      throw NeedsException('Niezrozumiała odpowiedź');
    }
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
        throw NeedsException(
          own is String && own.isNotEmpty ? own : message,
          // A route PA does not have answers without PA's error envelope.
          unsupported: (code == 404 || code == 405) && error == null,
        );
      case ApiTransientFailure(reason: final reason):
        throw NeedsException(reason);
      case ApiNotConfigured():
        throw NeedsException('Brak adresu personal-agent', unsupported: true);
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
