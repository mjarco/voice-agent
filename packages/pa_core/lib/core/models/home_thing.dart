import 'package:pa_core/core/models/needs.dart';

/// A thing personal-agent believes is or was at home, with what it goes by:
/// what the owner checks (its ADR-CORE-171).
class HomeThing {
  const HomeThing({
    required this.name,
    this.home,
    this.since,
    this.said = false,
    this.names = const [],
    this.byHand = false,
  });

  static List<HomeThing> listFrom(Object? raw) => [
    if (raw is List)
      for (final e in raw) ?_tryFromMap(e),
  ];

  static HomeThing? _tryFromMap(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final name = raw['thing'];
    final home = NeedHome.tryFromMap(raw);
    // An answer of a later personal-agent is not known here.
    if (name is! String || (home == null && raw['answer'] != 'unread')) {
      return null;
    }
    return HomeThing(
      name: name,
      home: home,
      since: DateTime.tryParse(raw['since'] as String? ?? '')?.toLocal(),
      said: raw['how'] == 'said',
      names: [
        for (final n in raw['names'] as List<dynamic>? ?? const [])
          if (n case {'name': final String called})
            (name: called, doubt: n['doubt'] == true),
      ],
      byHand: raw['by_hand'] == true,
    );
  }

  final String name;

  /// Null while nobody said how long such a thing lasts.
  final NeedHome? home;

  /// When it was bought, or [said] to be there.
  final DateTime? since;
  final bool said;

  /// The needed names taken for this thing, or perhaps this thing.
  final List<({String name, bool doubt})> names;

  /// Added by hand and nothing else tells of it, so it may be deleted.
  final bool byHand;

  /// When its usual time ends; null for a lasting one.
  DateTime? get until {
    final (from, days) = (since, home?.days);
    return from == null || days == null || days == 0
        ? null
        : DateTime(from.year, from.month, from.day + days);
  }
}
