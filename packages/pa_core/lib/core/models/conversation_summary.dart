// A short summary of a conversation, or of the span of it a matter joined,
// as personal-agent's `GET /conversations/{id}/summary` returns it (its
// ADR-CORE-140). Written by PA's model on request and kept; read tolerantly,
// only the text is required.

class ConversationSummary {
  const ConversationSummary({
    required this.conversationId,
    required this.text,
    this.fromEventId,
    this.toEventId,
    this.model = '',
    this.madeAt,
    this.seconds = 0,
    this.turns = 0,
    this.kept = false,
    this.current = true,
  });

  final String conversationId;
  final String? fromEventId;
  final String? toEventId;

  /// One to three sentences in the conversation's language.
  final String text;
  final String model;
  final DateTime? madeAt;

  /// How long the model took; 0 for a kept one.
  final double seconds;

  /// How many turns it was written from.
  final int turns;

  /// It was kept from an earlier ask, not written now.
  final bool kept;

  /// False only for a kept one asked with `write=0` after the conversation
  /// went on.
  final bool current;

  factory ConversationSummary.fromMap(Map<String, dynamic> map) =>
      ConversationSummary(
        conversationId: _string(map['conversation_id']),
        fromEventId: _optString(map['from_event_id']),
        toEventId: _optString(map['to_event_id']),
        text: _string(map['text']).trim(),
        model: _string(map['model']),
        madeAt: map['made_at'] is String
            ? DateTime.tryParse(map['made_at'] as String)
            : null,
        seconds: map['seconds'] is num ? (map['seconds'] as num).toDouble() : 0,
        turns: map['turns'] is int ? map['turns'] as int : 0,
        kept: map['kept'] == true,
        current: map['current'] != false,
      );
}

String _string(dynamic value) => value is String ? value : '';

String? _optString(dynamic value) =>
    value is String && value.isNotEmpty ? value : null;
