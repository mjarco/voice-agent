// What the owner opened on a screen (ADR-CORE-157 of personal-agent):
// attention, not progress. An older server has no such log.

/// What can be opened. The names are the wire's.
enum OpenedKind {
  matter,
  commitment,
  conversation,
  file;

  static OpenedKind? tryParse(Object? v) =>
      OpenedKind.values.where((e) => e.name == v).firstOrNull;
}

/// One opening, kept on the device until personal-agent has it.
class Opening {
  const Opening({
    required this.id,
    required this.kind,
    required this.ref,
    required this.openedAt,
  });

  /// This app's own: sent twice, it is kept once.
  final String id;
  final OpenedKind kind;

  /// The thing's id; for a file its path in PA's tree.
  final String ref;
  final DateTime openedAt;

  Map<String, dynamic> toMap() => {
    'id': id,
    'kind': kind.name,
    'ref': ref,
    'opened_at': openedAt.toUtc().toIso8601String(),
  };

  static Opening? tryFromMap(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final id = v['id'], ref = v['ref'], at = v['opened_at'];
    final kind = OpenedKind.tryParse(v['kind']);
    final time = at is String ? DateTime.tryParse(at) : null;
    if (id is! String || ref is! String || kind == null || time == null) {
      return null;
    }
    return Opening(id: id, kind: kind, ref: ref, openedAt: time);
  }
}

/// One row of "Ostatnio otwierane" (`GET /activity/opened`): a thing once,
/// however often it was opened.
class OpenedRow {
  const OpenedRow({
    required this.kind,
    required this.id,
    required this.title,
    this.status = '',
    this.gone = false,
    this.client = '',
    this.at,
  });

  final OpenedKind kind;
  final String id;
  final String title;
  final String status;

  /// personal-agent no longer has it: named, but not a way back.
  final bool gone;

  /// `web`, `desk`, `phone`: where it was opened last.
  final String client;
  final DateTime? at;

  bool get isOver =>
      const {'closed', 'done', 'archived', 'matter_closed'}.contains(status);

  /// When and where, in Polish: "dziś 14:05 · telefon · zamknięte".
  String line(DateTime now) {
    final t = at?.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    String when(DateTime t) {
      final days = DateTime.utc(now.year, now.month, now.day)
          .difference(DateTime.utc(t.year, t.month, t.day))
          .inDays;
      final hour = '${two(t.hour)}:${two(t.minute)}';
      return switch (days) {
        0 => 'dziś $hour',
        1 => 'wczoraj $hour',
        _ => '${two(t.day)}.${two(t.month)} $hour',
      };
    }

    return [
      if (t != null) when(t),
      ?switch (client) {
        'web' => 'przeglądarka',
        'desk' => 'komputer',
        'phone' => 'telefon',
        _ => null,
      },
      if (gone) 'usunięte' else if (isOver) 'zakończone',
    ].join(' · ');
  }

  /// Null for a row this app cannot open: no id, or a kind it does not know.
  static OpenedRow? tryFromMap(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final kind = OpenedKind.tryParse(v['kind']);
    final id = v['id'], title = v['title'], at = v['at'];
    if (kind == null || id is! String || id.isEmpty) return null;
    return OpenedRow(
      kind: kind,
      id: id,
      title: title is String ? title : '',
      status: v['status'] is String ? v['status'] as String : '',
      gone: v['gone'] == true,
      client: v['client'] is String ? v['client'] as String : '',
      at: at is String ? DateTime.tryParse(at) : null,
    );
  }
}
