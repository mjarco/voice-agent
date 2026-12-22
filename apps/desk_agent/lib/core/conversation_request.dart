import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A request to start a conversation about a matter with a first line, made
/// by a section that is not Rozmowy (A9: a triage's "Porozmawiaj"). The
/// Rozmowy section takes it, starts the conversation and opens it. In core so
/// the sections need not import each other.
class ConversationRequest {
  const ConversationRequest({required this.matterId, required this.starter});

  final String matterId;

  /// The owner's first line; PA's first question answers it.
  final String starter;
}

final conversationRequestProvider =
    StateProvider<ConversationRequest?>((ref) => null);
