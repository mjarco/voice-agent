/// Why something was not done on its day (personal-agent's ADR-CORE-165), in
/// the order shown. The triage knows the same words.
enum NotDoneReason {
  noTime('no_time', 'Brak czasu'),
  noOccasion('no_occasion', 'Nie było okazji'),
  waitingForSomeone('waiting_for_someone', 'Czekam na kogoś'),
  tooBig('too_big', 'Za duże'),
  unwanted('unwanted', 'Nieistotne'),
  forgot('forgot', 'Zapomniałem'),
  other('other', 'Inny powód');

  const NotDoneReason(this.wire, this.label);

  final String wire;
  final String label;

  static NotDoneReason? parse(Object? v) {
    for (final r in values) {
      if (r.wire == v) return r;
    }
    return null;
  }
}

/// A reason and the owner's own words, both optional.
class NotDoneWhy {
  const NotDoneWhy([this.reason, this.text = '']);

  /// None given.
  static const none = NotDoneWhy();

  final NotDoneReason? reason;
  final String text;

  Map<String, dynamic> toMap() => {
    if (reason != null) 'reason': reason!.wire,
    if (reason != null && text.isNotEmpty) 'reason_text': text,
  };

  factory NotDoneWhy.fromMap(Map<String, dynamic> m) => NotDoneWhy(
    NotDoneReason.parse(m['reason']),
    m['reason_text'] is String ? m['reason_text'] as String : '',
  );

  /// "brak czasu", the owner's words where there are some, "" without any.
  String get line => text.isNotEmpty ? text : reason?.label.toLowerCase() ?? '';
}

/// A one-off moved to a later day because it was not done.
class Postponement {
  const Postponement({
    required this.id,
    required this.from,
    required this.to,
    this.why = NotDoneWhy.none,
  });

  final String id;

  /// `YYYY-MM-DD`.
  final String from;
  final String to;
  final NotDoneWhy why;

  factory Postponement.fromMap(Map<String, dynamic> m) => Postponement(
    id: m['id'] as String? ?? '',
    from: m['from'] as String? ?? '',
    to: m['to'] as String? ?? '',
    why: NotDoneWhy.fromMap(m),
  );
}
