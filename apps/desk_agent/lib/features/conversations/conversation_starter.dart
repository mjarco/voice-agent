import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:uuid/uuid.dart';

import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

/// Starting a new conversation about a matter (A9: a triage's talk).
sealed class StartState {
  const StartState();
}

class StartIdle extends StartState {
  const StartIdle();
}

class Starting extends StartState {
  const Starting(this.starter);
  final String starter;
}

/// The first turn is answered: [conversation] is ready to open.
class Started extends StartState {
  const Started(this.conversation);
  final Conversation conversation;
}

class StartFailed extends StartState {
  const StartFailed(this.message);
  final String message;
}

/// Sends the request's first line into a new session on the matter's subject
/// and, once PA answers, hands back the conversation to open.
class ConversationStarter extends StateNotifier<StartState> {
  ConversationStarter(this._repository) : super(const StartIdle());

  final ChatRepository _repository;
  StreamSubscription<SseEvent>? _subscription;

  StartState get currentState => state;

  void start(ConversationRequest request) {
    if (state is Starting) return;
    state = Starting(request.starter);
    final sessionId = const Uuid().v4();
    var done = false;
    _subscription?.cancel();
    _subscription = _repository
        .streamChat(
          sessionId: sessionId,
          content: request.starter,
          idempotencyKey: const Uuid().v4(),
          subject: UtteranceSubject.matter(request.matterId).toJson(),
        )
        .listen(
      (event) {
        switch (event.event) {
          case 'result':
            done = true;
            try {
              final r = ChatResult.fromMap(
                  jsonDecode(event.data) as Map<String, dynamic>);
              final now = DateTime.now();
              if (mounted) {
                state = Started(Conversation(
                  conversationId: r.conversationId,
                  sessionId: sessionId,
                  status: ConversationStatus.open,
                  createdAt: now,
                  lastEventAt: now,
                  eventCount: 2,
                  firstMessagePreview: request.starter,
                  subject: 'matter',
                  matterId: request.matterId,
                ));
              }
            } on Object {
              if (mounted) state = const StartFailed('PA nie odpowiedziało');
            }
          case 'error':
            done = true;
            if (mounted) state = StartFailed(_message(event.data));
        }
      },
      onError: (Object e) {
        if (mounted) state = StartFailed(_message('$e'));
      },
      onDone: () {
        if (mounted && !done && state is Starting) {
          state = const StartFailed('PA nie odpowiedziało');
        }
      },
      cancelOnError: true,
    );
  }

  /// Back to idle once the caller has opened the conversation or shown the
  /// failure.
  void reset() {
    if (mounted) state = const StartIdle();
  }

  String _message(String data) {
    try {
      final json = jsonDecode(data);
      if (json is Map && json['error'] is String) return json['error'] as String;
    } on Object {
      // not JSON
    }
    return data.isEmpty ? 'Nie udało się zacząć rozmowy.' : data;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

/// Kept alive while the owner may switch sections during the first answer.
final conversationStarterProvider =
    StateNotifierProvider<ConversationStarter, StartState>((ref) {
  return ConversationStarter(ref.watch(chatRepositoryProvider));
});
