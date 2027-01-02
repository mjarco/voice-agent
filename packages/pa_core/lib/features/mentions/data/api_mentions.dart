import 'dart:convert';

import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/network/api_client.dart';

/// The links in the owner's texts, over `/mentions` (personal-agent's
/// ADR-CORE-170).
class ApiMentions {
  const ApiMentions(this._api);

  final ApiClient _api;

  /// Every link that stands now; empty from an older personal-agent.
  Future<List<Mention>> all() async => [
    for (final m in await _list('/mentions')) ?Mention.tryFromMap(m),
  ];

  /// What a link may open now, files left out.
  Future<List<MentionRef>> targets() async => [
    for (final t in await _list('/mentions/targets')) ?MentionRef.tryFromMap(t),
  ];

  /// Keeps [links] put in the texts of [source], just saved. False when
  /// personal-agent did not take them. With [line] the words must stand in
  /// it, and ones that do not are no failure.
  Future<bool> add(
    MentionRef source,
    List<PickedMention> links, {
    String? line,
  }) async {
    final r = await _api.postJson(
      '/mentions',
      data: {
        'source': source.toMap(),
        'links': [
          for (final l in links)
            {'label': l.label, 'target': l.target.toMap(), 'in': ?line},
        ],
      },
    );
    return r is ApiSuccess ||
        (line != null && r is ApiPermanentFailure && r.statusCode == 422);
  }

  /// Takes the link off its words; false when it was not done.
  Future<bool> remove(Mention m) async {
    final r = await _api.request(
      'DELETE',
      '/mentions/${m.source.kind}/${Uri.encodeComponent(m.source.id)}',
      queryParameters: {'label': m.label},
    );
    return r is ApiSuccess;
  }

  Future<List<Object?>> _list(String path) async {
    final r = await _api.get(path);
    if (r is ApiSuccess) {
      final body = r.body == null ? null : jsonDecode(r.body!);
      final data = body is Map ? body['data'] : null;
      return data is List ? data : const [];
    }
    if (r is ApiPermanentFailure && r.statusCode == 404) return const [];
    throw MentionsException('$r');
  }
}

class MentionsException implements Exception {
  const MentionsException(this.message);
  final String message;
  @override
  String toString() => message;
}
