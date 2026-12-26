// What kind of thing a commitment or a matter is, and how much it matters
// (ADR-CORE-156 of personal-agent): PA guesses, the owner's word stands. An
// older server sends neither, and nothing is shown.

/// The kind and the importance of a commitment or a matter.
class Nature {
  const Nature({
    this.kind = '',
    this.kindLabel = '',
    this.kindBy = '',
    this.importance = '',
    this.importanceLabel = '',
    this.importanceBy = '',
    this.fields = const [],
    this.needsDate = false,
  });

  /// `deadline`, `errand`, `idea`, `ongoing`; empty while not known.
  final String kind;

  /// PA's word for it, in Polish.
  final String kindLabel;

  /// `owner`, `agent` (a guess) or `matter` (passed on from the matter above).
  final String kindBy;

  /// `high`, `normal`, `low`; empty while not known.
  final String importance;
  final String importanceLabel;
  final String importanceBy;

  /// The answers worth having for the kind, also those not given yet.
  final List<NatureField> fields;

  /// A deadline without its date.
  final bool needsDate;

  bool get kindGuessed => kind.isNotEmpty && kindBy != 'owner';
  bool get importanceGuessed => importance.isNotEmpty && importanceBy != 'owner';
  bool get isHigh => importance == 'high';
  bool get isIdea => kind == 'idea';

  /// Null when [v] says neither a kind nor an importance.
  static Nature? tryFromMap(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final kind = _string(v['kind']), importance = _string(v['importance']);
    if (kind.isEmpty && importance.isEmpty) return null;
    final fields = v['fields'];
    return Nature(
      kind: kind,
      kindLabel: _string(v['kind_label']),
      kindBy: _string(v['kind_by']),
      importance: importance,
      importanceLabel: _string(v['importance_label']),
      importanceBy: _string(v['importance_by']),
      fields: fields is List
          ? fields.map(NatureField.tryFromMap).nonNulls.toList()
          : const [],
      needsDate: v['needs_date'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
    'kind': kind,
    'kind_label': kindLabel,
    'kind_by': kindBy,
    'importance': importance,
    'importance_label': importanceLabel,
    'importance_by': importanceBy,
    'fields': [for (final f in fields) f.toMap()],
    if (needsDate) 'needs_date': true,
  };
}

/// One answer a kind asks for: who demands it, on what occasion, the smallest
/// try.
class NatureField {
  const NatureField({required this.key, required this.label, this.value = ''});

  final String key;

  /// The question, in Polish.
  final String label;
  final String value;

  static NatureField? tryFromMap(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final key = _string(v['key']);
    if (key.isEmpty) return null;
    return NatureField(
      key: key,
      label: _string(v['label']),
      value: _string(v['value']),
    );
  }

  Map<String, dynamic> toMap() => {'key': key, 'label': label, 'value': value};
}

/// How a passed date reads. In `/agenda` a passed idea stays `overdue` with
/// the tone `none`: it is not late.
enum Lateness {
  /// No date passed, or it means nothing.
  none,

  /// Passed, from a server that knows no kinds: drawn as before them.
  plain,

  /// A date the owner set has passed.
  orange,

  /// A deadline somebody demands has passed.
  red;

  bool get isLate => this != none;

  /// From a row's `overdue` (or, for a count, whether any is) and its `tone`.
  static Lateness of({required bool overdue, Object? tone}) => !overdue
      ? none
      : switch (tone) {
          'none' => none,
          'red' => red,
          'orange' => orange,
          _ => plain,
        };

  /// For a commitment whose day this app found passed itself.
  static Lateness ofNature({required bool overdue, Nature? nature}) => of(
    overdue: overdue,
    tone: nature == null
        ? null
        : switch (nature.kind) {
            'idea' => 'none',
            'deadline' => 'red',
            _ => 'orange',
          },
  );

  /// The `tone` it was read from, for a copy kept on the device.
  String? get tone => switch (this) {
    none => 'none',
    plain => null,
    orange => 'orange',
    red => 'red',
  };
}

/// The words to offer (`GET /kinds`).
class NatureWords {
  const NatureWords({required this.kinds, required this.importances});

  final List<KindWord> kinds;

  /// `(importance, label)`, the highest first.
  final List<(String, String)> importances;

  KindWord? kind(String kind) => kinds.where((k) => k.kind == kind).firstOrNull;

  static NatureWords fromMap(Map<String, dynamic> m) {
    List<Map<String, dynamic>> list(Object? v) =>
        v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];
    return NatureWords(
      kinds: [
        for (final k in list(m['kinds']))
          if (_string(k['kind']).isNotEmpty)
            KindWord(
              _string(k['kind']),
              _string(k['label']),
              list(k['fields']).map(NatureField.tryFromMap).nonNulls.toList(),
            ),
      ],
      importances: [
        for (final i in list(m['importances']))
          if (_string(i['importance']).isNotEmpty)
            (_string(i['importance']), _string(i['label'])),
      ],
    );
  }
}

/// A kind with PA's word for it and the answers it asks for.
class KindWord {
  const KindWord(this.kind, this.label, this.fields);

  final String kind;
  final String label;
  final List<NatureField> fields;
}

String _string(Object? v) => v is String ? v : '';
