// What moved lately (ADR-CORE-152 of personal-agent): progress and
// attention, told beside the terms and never instead of them. A commitment
// or a matter carries its last move of the past week; an older server sends
// none, and nothing is marked.

/// The last move of a commitment or a matter.
class Moved {
  const Moved({required this.line, this.at, this.kind = '', this.text = ''});

  /// Ready to show, in Polish: "ruszone wczoraj: …".
  final String line;
  final DateTime? at;

  /// `said`, `file`, `tick`, `task`, `status`, `next_step`, `waiting_for`.
  final String kind;
  final String text;

  /// Null when [v] is no move, or has no line to show.
  static Moved? tryFromMap(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final line = _string(v['line']);
    if (line.isEmpty) return null;
    return Moved(
      line: line,
      at: _time(v['at']),
      kind: _string(v['kind']),
      text: _string(v['text']),
    );
  }

  Map<String, dynamic> toMap() => {
    'line': line,
    if (at != null) 'at': at!.toUtc().toIso8601String(),
    'kind': kind,
    'text': text,
  };
}

/// What a row of "Ostatnio ruszone" is about.
enum MovedSubject {
  matter,
  commitment,
  conversation;

  static MovedSubject? tryParse(Object? v) =>
      MovedSubject.values.where((e) => e.name == v).firstOrNull;
}

/// One row of "Ostatnio ruszone" (`GET /activity/moved`): a top-level matter
/// with the moves of its whole tree, a commitment in no matter, or a
/// conversation that belongs to none.
class MovedRow {
  const MovedRow({
    required this.subject,
    required this.id,
    required this.title,
    required this.line,
    this.at,
  });

  final MovedSubject subject;
  final String id;
  final String title;
  final String line;
  final DateTime? at;

  /// Null for a row this app cannot open: no id, or a kind it does not know.
  static MovedRow? tryFromMap(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final subject = MovedSubject.tryParse(v['kind']);
    final id = _string(v['id']);
    if (subject == null || id.isEmpty) return null;
    return MovedRow(
      subject: subject,
      id: id,
      title: _string(v['title']),
      line: _string(v['line']),
      at: _time(v['at']),
    );
  }
}

/// One entry of a commitment's progress: a sentence the owner said, or a file
/// saved in its folder.
class ProgressEntry {
  const ProgressEntry({
    required this.id,
    required this.text,
    this.isFile = false,
    this.createdAt,
  });

  final String id;
  final String text;
  final bool isFile;
  final DateTime? createdAt;

  static ProgressEntry? tryFromMap(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final id = _string(v['id']);
    if (id.isEmpty) return null;
    return ProgressEntry(
      id: id,
      text: _string(v['text']),
      isFile: v['kind'] == 'file',
      createdAt: _time(v['created_at']),
    );
  }
}

String _string(Object? v) => v is String ? v : '';

DateTime? _time(Object? v) => v is String ? DateTime.tryParse(v) : null;
