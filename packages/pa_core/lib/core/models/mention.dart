/// A thing a link in the owner's text stands in or opens (personal-agent's
/// ADR-CORE-170). [kind] is kept as personal-agent writes it, so a kind this
/// version does not know is still carried.
class MentionRef {
  const MentionRef(this.kind, this.id, [this.name = '']);

  static const commitment = 'commitment';
  static const matter = 'matter';
  static const recipe = 'recipe';
  static const file = 'file';
  static const pin = 'pin';
  static const shopping = 'shopping';
  static const conversation = 'conversation';

  static MentionRef? tryFromMap(Object? raw) {
    if (raw is! Map) return null;
    final (kind, id) = (raw['kind'], raw['id']);
    if (kind is! String || id is! String || kind.isEmpty || id.isEmpty) {
      return null;
    }
    return MentionRef(kind, id, raw['name'] is String ? raw['name'] : '');
  }

  final String kind;
  final String id;
  final String name;

  Map<String, dynamic> toMap() => {'kind': kind, 'id': id};

  /// The same thing, whatever it is called.
  @override
  bool operator ==(Object other) =>
      other is MentionRef && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => '$kind/$id';
}

/// A link that stands now: words of [source] that open [target].
class Mention {
  const Mention({
    required this.source,
    required this.target,
    required this.label,
    this.found = const [],
  });

  static Mention? tryFromMap(Object? raw) {
    if (raw is! Map) return null;
    final source = MentionRef.tryFromMap(raw['source']);
    final target = MentionRef.tryFromMap(raw['target']);
    final label = raw['label'];
    if (source == null || target == null || label is! String) return null;
    return Mention(
      source: source,
      target: target,
      label: label,
      found: [
        for (final f in raw['found'] is List ? raw['found'] as List : const [])
          if (f is String && f.isNotEmpty) f,
      ],
    );
  }

  final MentionRef source;
  final MentionRef target;
  final String label;

  /// The words it stands on, as written in the source's texts; empty for a
  /// file, whose markdown shows them.
  final List<String> found;
}

/// A link put in a text not saved yet.
typedef PickedMention = ({String label, MentionRef target});
