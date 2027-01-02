import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/mentions/data/api_mentions.dart';

import 'package:desk_agent/core/mentions/mention_words.dart';

/// A link picked with @ in a field, until that field's text is saved.
class _Pick {
  _Pick(this.field, this.link, this.text);

  /// The controller of the field it was picked in.
  Object field;
  final PickedMention link;

  /// The field's text, as it was last.
  String text;

  /// Set once the field is gone or emptied: how long its save may still come.
  DateTime? until;
}

/// The links picked with @ in texts not saved yet. A pick belongs to the text
/// of its field and goes with that text only: the same words in another text
/// are not linked, for the owner never said so.
class PickedMentions {
  PickedMentions({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _picks = <_Pick>[];

  /// For a dialog that closes and then saves.
  static const _grace = Duration(seconds: 15);

  /// More than this many picks back was never saved.
  static const _most = 50;

  /// [label], now in [text] of [field], opens [target].
  void add(Object field, String label, MentionRef target, String text) {
    _picks
      ..removeWhere((p) => identical(p.field, field) && p.link.label == label)
      ..add(_Pick(field, (label: label, target: target), text));
    if (_picks.length > _most) _picks.removeAt(0);
  }

  /// The text of [field] changed. An emptied one was sent or given up.
  void wrote(Object field, String text) {
    for (final p in _picks.where((p) => identical(p.field, field))) {
      if (p.until != null) continue;
      if (text.trim().isEmpty) {
        p.until = _now().add(_grace);
      } else {
        p.text = text;
      }
    }
  }

  /// [field] is shown no more.
  void left(Object field) {
    for (final p in _picks.where((p) => identical(p.field, field))) {
      p.until ??= _now().add(_grace);
    }
  }

  /// [field] is shown, with [text]. Picks made in it before count again; with
  /// [draft] also those of an earlier field that held the same text.
  void shown(Object field, String text, {bool draft = false}) {
    if (text.trim().isEmpty) return;
    for (final p in _picks.where((p) => p.until != null)) {
      final same = draft && p.text.trim() == text.trim();
      if (!same && !(identical(p.field, field) && _saves(text, p))) continue;
      p
        ..field = field
        ..text = text
        ..until = null;
    }
  }

  /// The picks whose text is among [saved], taken out; [putBack] returns them
  /// when the save fails.
  List<PickedMention> take(Iterable<String> saved) {
    final now = _now();
    final found = [
      for (final p in _picks.reversed)
        if (!(p.until?.isBefore(now) ?? false) &&
            saved.any((s) => _saves(s, p)))
          p,
    ];
    _picks.removeWhere(found.contains);
    final links = <String, _Pick>{};
    for (final p in found) {
      // The words of one text open one thing: the last one picked.
      links.putIfAbsent(p.link.label, () => p);
    }
    for (final p in links.values) {
      _taken[p.link] = p;
    }
    return [for (final p in links.values) p.link];
  }

  final _taken = <PickedMention, _Pick>{};

  void putBack(Iterable<PickedMention> links) {
    for (final l in links) {
      final p = _taken[l];
      if (p != null && !_picks.contains(p)) _picks.add(p..until = null);
    }
  }

  bool get isEmpty => _picks.isEmpty;

  /// Whether [saved] is the text of the pick: it has the whole line with the
  /// words. By lines, since a form may cut its text into steps.
  static bool _saves(String saved, _Pick p) {
    final lines = {for (final l in saved.split('\n')) _bare(l)};
    return p.text
        .split('\n')
        .any((l) => standsIn(l, p.link.label) && lines.contains(_bare(l)));
  }

  static String _bare(String line) =>
      line.trim().replaceFirst(RegExp(r'^- '), '').trim();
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

  // "What moved" said in a triage is said of its subject.
  MentionRef? subject() {
    final d = answer is Map ? answer['data'] : null;
    if (d is! Map) return null;
    return switch ((d['subject_kind'], d['subject_id'])) {
      ('matter', final String id) => MentionRef(MentionRef.matter, id),
      (String(), final String id) => MentionRef(MentionRef.commitment, id),
      _ => null,
    };
  }

  // A new thing is posted to its list, an old one changed in its place; any
  // other POST (a name to propose) saves no text.
  final changed = method != 'POST';
  return switch (at) {
    ['triages', _, 'moved'] => subject(),
    ['routines', _, 'progress'] => ref(MentionRef.commitment, 1),
    ['matters', _, 'entries' || 'progress'] => ref(
      MentionRef.matter,
      1,
    ),
    ['routines'] when !changed => ref(MentionRef.commitment, 1),
    ['routines', _] when changed => ref(MentionRef.commitment, 1),
    ['matters'] when !changed => ref(MentionRef.matter, 1),
    ['matters', _] when changed => ref(MentionRef.matter, 1),
    ['pins'] when !changed => ref(MentionRef.pin, 1),
    ['pins', _] when changed => ref(MentionRef.pin, 1),
    ['shopping', 'items'] when !changed => ref(MentionRef.shopping, 2),
    ['shopping', 'items', _] when changed => ref(MentionRef.shopping, 2),
    ['diet', 'own-meals'] when !changed => ref(MentionRef.recipe, 2),
    ['diet', 'own-meals', _] when changed => ref(MentionRef.recipe, 2),
    _ => null,
  };
}

bool _mayHoldLinks(String method, String path) =>
    writtenThing(method, path, const {
      'data': {'id': '?', 'subject_kind': 'matter', 'subject_id': '?'},
    }) !=
    null;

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
    Future<ApiResult> send() => super.request(
      method,
      path,
      data: data,
      queryParameters: queryParameters,
    );
    if (picked.isEmpty || data == null || !_mayHoldLinks(method, path)) {
      return send();
    }
    // Before the save: a form may empty its field while it runs.
    final links = picked.take(_strings(data));
    final result = await send();
    if (result is! ApiSuccess) {
      picked.putBack(links);
      return result;
    }
    Object? answer;
    try {
      answer = result.body == null ? null : jsonDecode(result.body!);
    } on FormatException {
      answer = null;
    }
    final source = writtenThing(method, path, answer);
    if (source != null) await keep(source, links);
    return result;
  }

  /// Keeps [links] of the text of [source], just saved.
  Future<void> keep(MentionRef source, List<PickedMention> links) async {
    final others = [
      for (final l in links)
        if (l.target != source) l,
    ];
    if (others.isEmpty) return;
    if (!await ApiMentions(this).add(source, others)) onFailed?.call();
  }
}
