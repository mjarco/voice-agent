import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/mentions/data/api_mentions.dart';

/// The links picked with @ in texts not saved yet. One for the window: a pick
/// belongs to the first saved text that holds its words. One whose field is
/// gone counts only a moment longer, so that the same words typed later in
/// another text are not linked.
class PickedMentions {
  PickedMentions({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _picked = <PickedMention>[];
  final _until = <String, DateTime>{};

  /// For a dialog that closes and then saves.
  static const _grace = Duration(seconds: 15);

  /// A pick forgotten this many picks later was never saved.
  static const _most = 50;

  void add(String label, MentionRef target) {
    _until.remove(label);
    _picked
      ..removeWhere((p) => p.label == label)
      ..add((label: label, target: target));
    if (_picked.length > _most) _picked.removeAt(0);
  }

  /// The field of the picks [labels] is gone.
  void expire(Iterable<String> labels) {
    for (final l in labels) {
      _until[l] = _now().add(_grace);
    }
  }

  /// The picks whose words stand in [texts], taken out.
  List<PickedMention> take(Iterable<String> texts) {
    final now = _now();
    _picked.removeWhere((p) => _until[p.label]?.isBefore(now) ?? false);
    _until.removeWhere((l, t) => t.isBefore(now));
    final found = [
      for (final p in _picked)
        if (texts.any((t) => t.contains(p.label))) p,
    ];
    _picked.removeWhere(found.contains);
    return found;
  }

  bool get isEmpty => _picked.isEmpty;
}

/// What a write changed, whose texts may hold links; null for a write whose
/// texts hold none. In one place, so that every form that saves through
/// personal-agent keeps its links, and none has to know of them.
@visibleForTesting
MentionRef? writtenThing(String method, String path, Object? answer) {
  if (method != 'POST' && method != 'PATCH' && method != 'PUT') return null;
  final at = path.split('/').where((s) => s.isNotEmpty).toList();
  MentionRef? ref(String kind, int place) {
    if (at.length > place) return MentionRef(kind, at[place]);
    // A new one: its id is in the answer.
    var d = answer is Map ? answer['data'] : null;
    for (final k in const ['item', 'pin']) {
      if (d is Map && d[k] is Map) d = d[k];
    }
    final id = d is Map ? d['id'] ?? d['record_id'] : null;
    return id is String && id.isNotEmpty ? MentionRef(kind, id) : null;
  }

  return switch (at) {
    ['routines'] ||
    ['routines', _] ||
    ['routines', _, 'progress'] => ref(MentionRef.commitment, 1),
    ['matters'] ||
    ['matters', _] ||
    ['matters', _, 'entries' || 'progress'] => ref(MentionRef.matter, 1),
    ['pins'] || ['pins', _] => ref(MentionRef.pin, 1),
    ['shopping', 'items'] ||
    ['shopping', 'items', _] => ref(MentionRef.shopping, 2),
    ['diet', 'own-meals'] ||
    ['diet', 'own-meals', _] => ref(MentionRef.recipe, 2),
    _ => null,
  };
}

/// The strings of a JSON value.
Iterable<String> _strings(Object? v) => switch (v) {
  String() => [v],
  List() => v.expand(_strings),
  Map() => v.values.expand(_strings),
  _ => const [],
};

/// The client that, after a text is saved, keeps the links picked in it.
class LinkingApiClient extends ApiClient {
  LinkingApiClient({
    required this.picked,
    this.onFailed,
    super.dio,
    super.baseUrl,
    super.token,
  });

  final PickedMentions picked;

  /// The text was saved and its links were not.
  final VoidCallback? onFailed;

  @override
  Future<ApiResult> request(
    String method,
    String path, {
    Map<String, dynamic>? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    final result = await super.request(
      method,
      path,
      data: data,
      queryParameters: queryParameters,
    );
    if (picked.isEmpty || data == null || result is! ApiSuccess) return result;
    Object? answer;
    try {
      answer = result.body == null ? null : jsonDecode(result.body!);
    } on FormatException {
      answer = null;
    }
    final source = writtenThing(method, path, answer);
    if (source != null) await keep(source, _strings(data));
    return result;
  }

  /// Keeps the picks standing in [texts] of [source], just saved.
  Future<void> keep(MentionRef source, Iterable<String> texts) async {
    final links = picked.take(texts.toList())
      ..removeWhere((p) => p.target == source);
    if (links.isEmpty) return;
    if (!await ApiMentions(this).add(source, links)) onFailed?.call();
  }
}
