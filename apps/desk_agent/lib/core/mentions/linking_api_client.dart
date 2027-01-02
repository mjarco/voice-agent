import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/mentions/data/api_mentions.dart';

import 'package:desk_agent/core/mentions/mention_words.dart';

/// A link picked with @ in a field, until that field's text is saved.
class MentionPick {
  MentionPick._(this._field, this.label, this.target, this._line);

  final _Field _field;
  final String label;
  final MentionRef target;

  /// Of the field's lines, the one it was put in, as since edited; -1 when
  /// it was taken out.
  int _line;

  /// The line as it was taken to be saved.
  String _saved = '';

  String get _words => _field.line(_line);

  /// Whether its words were saved as they were put in. Corrected ones ("do
  /// Kuchni") are for personal-agent to know.
  bool get asPicked => standsIn(_saved, label);
}

/// A text field with @: its text, and when it was last written in.
class _Field {
  _Field(this.controller);

  Object controller;
  List<String> lines = const [];
  int turn = 0;

  /// Set once it is gone or emptied: how long its save may still come.
  DateTime? until;

  String line(int i) => i >= 0 && i < lines.length ? _bare(lines[i]) : '';
  bool has(String bare) => lines.any((l) => _bare(l) == bare);
}

String _bare(String line) =>
    line.trim().replaceFirst(RegExp(r'^- '), '').trim();

/// The links picked with @ in texts not saved yet. A pick belongs to the line
/// of its field it was put in and goes with that line only: the same words in
/// another text are not linked, for the owner never said so.
class PickedMentions {
  PickedMentions({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _fields = <_Field>[];
  final _picks = <MentionPick>[];
  var _turn = 0;

  /// For a dialog that closes and then saves.
  static const _grace = Duration(seconds: 15);

  /// More than this many picks back was never saved.
  static const _most = 50;

  _Field _of(Object controller) =>
      _fields.where((f) => identical(f.controller, controller)).firstOrNull ??
      (_fields..add(_Field(controller))).last;

  /// [label], now in [text] of the field, opens [target].
  void add(Object controller, String label, MentionRef target, String text) {
    wrote(controller, text);
    final f = _of(controller);
    final line = f.lines.indexWhere((l) => standsIn(l, label));
    if (line < 0) return;
    _picks
      ..removeWhere((p) => p._field == f && p.label == label)
      ..add(MentionPick._(f, label, target, line));
    if (_picks.length > _most) _picks.removeAt(0);
  }

  /// The text of the field changed. An emptied one was sent or given up.
  void wrote(Object controller, String text) {
    final f = _of(controller);
    final before = f.lines;
    _read(controller, text);
    if (!listEquals(before, f.lines)) f.turn = ++_turn;
  }

  void _read(Object controller, String text) {
    final f = _of(controller);
    if (text.trim().isEmpty) {
      f.until ??= _now().add(_grace);
      return;
    }
    final lines = text.split('\n');
    // Another text after an emptied one: its picks are not this text's.
    if (f.until != null && !_cameBack(f, lines)) {
      _picks.removeWhere((p) => p._field == f);
    }
    for (final p in _picks.where((p) => p._field == f)) {
      p._line = _follow(p, f.lines, lines);
    }
    f
      ..until = null
      ..lines = lines;
  }

  /// Undone, or a message given back.
  bool _cameBack(_Field f, List<String> lines) => _picks.any(
    (p) =>
        p._field == f &&
        p._words.isNotEmpty &&
        lines.any((l) => _bare(l) == p._words),
  );

  /// Where the line of [p] is after an edit.
  static int _follow(MentionPick p, List<String> old, List<String> now) {
    var head = 0;
    while (head < old.length && head < now.length && old[head] == now[head]) {
      head++;
    }
    var at = p._line;
    // Counted from the end when the edit was above it.
    final fromEnd = at - old.length + now.length;
    if (at >= head &&
        at < old.length &&
        fromEnd >= 0 &&
        old[at] == now[fromEnd]) {
      at = fromEnd;
    }
    if (at >= 0 && at < now.length && standsIn(now[at], p.label)) return at;
    final moved = now.indexWhere((l) => standsIn(l, p.label));
    if (moved >= 0) return moved;
    return at < now.length ? at : -1; // its line is gone
  }

  /// The field is shown no more.
  void left(Object controller) {
    _of(controller).until ??= _now().add(_grace);
    // Kept a while, as a message in flight may come back to its field.
    final idle = _fields
        .where((f) => f.until != null && !_picks.any((p) => p._field == f))
        .toList();
    if (idle.length > _most) _fields.remove(idle.first);
  }

  /// The field is shown, with [text]. With [draft] it takes up the picks of an
  /// earlier field that was left with the same text.
  void shown(Object controller, String text, {bool draft = false}) {
    if (draft && text.trim().isNotEmpty) {
      final lines = text.split('\n');
      for (final f in _fields) {
        if (f.until != null && listEquals(f.lines, lines)) {
          f.controller = controller;
        }
      }
    }
    if (text.trim().isNotEmpty) _read(controller, text);
  }

  /// The picks whose line is among the texts [saved], taken out; [putBack]
  /// returns them when the save fails.
  List<MentionPick> take(Iterable<String> saved) {
    final now = _now();
    final count = <String, int>{};
    for (final s in saved) {
      for (final l in s.split('\n').map(_bare)) {
        if (l.isNotEmpty) count[l] = (count[l] ?? 0) + 1;
      }
    }
    // Two fields may hold the same line; the one written in last is saved.
    final of = <String, Set<_Field>>{};
    for (final MapEntry(key: line, value: n) in count.entries) {
      final holders = [
        for (final f in _fields)
          if (!(f.until?.isBefore(now) ?? false) && f.has(line)) f,
      ]..sort((a, b) => b.turn.compareTo(a.turn));
      of[line] = holders.take(n).toSet();
    }
    final links = <String, MentionPick>{};
    final found = {
      for (final p in _picks.reversed)
        if (of[p._words]?.contains(p._field) ?? false) p,
    };
    _picks.removeWhere(found.contains);
    for (final p in found) {
      // The words of one text open one thing: the last one picked.
      links.putIfAbsent(p.label, () => p.._saved = p._words);
    }
    // Saved, a field holds its lines no more, until it is written in again.
    for (final f in of.values.expand((f) => f).toSet()) {
      if (!_picks.any((p) => p._field == f) &&
          found.every((p) => p._field != f)) {
        f.lines = const [];
      }
    }
    return links.values.toList();
  }

  /// The fields of [picks] hold them no more, until written in again.
  void saved(Iterable<MentionPick> picks) {
    for (final f in {for (final p in picks) p._field}) {
      if (!_picks.any((p) => p._field == f)) f.lines = const [];
    }
  }

  void putBack(Iterable<MentionPick> picks) {
    for (final p in picks) {
      if (!_picks.contains(p)) _picks.add(p);
      if (!_fields.contains(p._field)) _fields.add(p._field);
    }
  }

  bool get isEmpty => _picks.isEmpty;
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
    ['matters', _, 'entries' || 'progress'] => ref(MentionRef.matter, 1),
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

  /// Keeps [picks] of the text of [source], just saved.
  Future<void> keep(MentionRef source, List<MentionPick> picks) async {
    picked.saved(picks);
    final api = ApiMentions(this);
    PickedMention link(MentionPick p) => (label: p.label, target: p.target);
    final others = picks.where((p) => p.target != source);
    final sure = [
      for (final p in others)
        if (p.asPicked) link(p),
    ];
    var kept = sure.isEmpty || await api.add(source, sure);
    for (final p in others.where((p) => !p.asPicked)) {
      // Its words were corrected, or taken out and no link is wanted.
      kept = await api.add(source, [link(p)], line: p._saved) && kept;
    }
    if (!kept) onFailed?.call();
  }
}
