/// What a commitment, a matter or a planned meal needs (ADR-CORE-167 of
/// personal-agent).
library;

/// What can need things.
enum NeedSubjectKind {
  commitment,
  matter,
  meal;

  /// Null for a kind this version does not know.
  static NeedSubjectKind? tryParse(Object? raw) {
    for (final k in values) {
      if (k.name == raw) return k;
    }
    return null;
  }
}

/// A commitment, a matter or a planned meal, by its name; also what a
/// shopping item is bought for.
class NeedSubject {
  const NeedSubject({
    required this.kind,
    required this.id,
    required this.name,
    this.day,
  });

  /// Null when it is of a kind this version does not know.
  static NeedSubject? tryFromMap(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final kind = NeedSubjectKind.tryParse(raw['kind']);
    final id = raw['id'];
    if (kind == null || id is! String || id.isEmpty) return null;
    return NeedSubject(
      kind: kind,
      id: id,
      name: raw['name'] as String? ?? '',
      day: raw['day'] as String?,
    );
  }

  static List<NeedSubject> listFrom(Object? raw) => [
    if (raw is List)
      for (final e in raw) ?tryFromMap(e),
  ];

  final NeedSubjectKind kind;
  final String id;
  final String name;

  /// `yyyy-mm-dd` of a planned meal.
  final String? day;
}

enum NeedState {
  /// Waits for the owner's answer.
  proposed,

  /// To be bought, once what needs it is taken up.
  approved,

  /// The owner turned it down.
  unneeded,

  /// The owner has it.
  have;

  static NeedState parse(Object? raw) => values.firstWhere(
    (s) => s.name == raw,
    // A later personal-agent's state is not the owner's answer.
    orElse: () => proposed,
  );
}

/// Where an approved need stands.
enum NeedPlace {
  background,
  list,
  bought;

  static NeedPlace? tryParse(Object? raw) {
    for (final p in values) {
      if (p.name == raw) return p;
    }
    return null;
  }
}

class Need {
  const Need({
    required this.id,
    required this.text,
    required this.state,
    this.front = false,
    this.place,
  });

  factory Need.fromMap(Map<String, dynamic> map) => Need(
    id: map['id'] as String? ?? '',
    text: map['text'] as String,
    state: NeedState.parse(map['state']),
    front: map['front'] == true,
    place: NeedPlace.tryParse(map['place']),
  );

  /// Empty for an ingredient offered by a recipe and not answered yet.
  final String id;
  final String text;
  final NeedState state;

  /// Put on the list by hand, whether or not its subject is taken up.
  final bool front;
  final NeedPlace? place;

  bool get isStored => id.isNotEmpty;
}

/// A subject with what it needs.
class NeedBoard {
  const NeedBoard({
    required this.subject,
    this.buying = false,
    this.switched = false,
    this.buyingMatterId,
    this.missing = 0,
    this.waiting = 0,
    this.ready = false,
    this.needs = const [],
  });

  factory NeedBoard.fromMap(Map<String, dynamic> map) {
    final subject = NeedSubject.tryFromMap(map['subject']);
    if (subject == null) throw const FormatException('a board of no subject');
    return NeedBoard(
      subject: subject,
      buying: map['buying'] == true,
      switched: map['switched'] == true,
      buyingMatterId: map['buying_matter_id'] as String?,
      missing: (map['missing'] as num?)?.toInt() ?? 0,
      waiting: (map['waiting'] as num?)?.toInt() ?? 0,
      ready: map['ready'] == true,
      needs: [
        for (final e in map['needs'] as List<dynamic>? ?? const [])
          Need.fromMap(e as Map<String, dynamic>),
      ],
    );
  }

  final NeedSubject subject;

  /// Taken up: what is approved goes on the shopping list.
  final bool buying;

  /// By its own switch; else by the one of [buyingMatterId], or as a meal.
  final bool switched;
  final String? buyingMatterId;

  /// Approved and not bought.
  final int missing;

  /// Proposals not answered yet.
  final int waiting;

  /// Everything it needs is there.
  final bool ready;
  final List<Need> needs;
}
