import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agent_action.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

import 'package:desk_agent/features/conversations/conversation_proposals_controller.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

/// The state of sending one message into a conversation.
sealed class ChatSendState {
  const ChatSendState();
}

/// Nothing in flight; the compose field is ready.
class ChatIdle extends ChatSendState {
  const ChatIdle();
}

/// A message is on its way and the agent is answering. [pending] is the text
/// the owner just sent (shown as a bubble until the canonical turns arrive);
/// [progress] is a short note while the agent works, or null.
class ChatSending extends ChatSendState {
  const ChatSending({required this.pending, this.progress});
  final String pending;
  final String? progress;
}

/// The send failed; [message] is shown and the typed [pending] text is kept so
/// the owner can retry.
class ChatSendError extends ChatSendState {
  const ChatSendError({required this.message, required this.pending});
  final String message;
  final String pending;
}

/// Sends a message into one conversation and streams the agent's reply
/// (`tool_use` progress, then a terminal `result`, or an `error`). On a result
/// it asks the detail screen to re-read the turns, so the owner's message and
/// the agent's reply appear from the canonical event list. A3 D16.
class ConversationChatController extends StateNotifier<ChatSendState> {
  ConversationChatController(this._repository, {required this.onAnswered})
      : super(const ChatIdle());

  final ChatRepository _repository;

  /// Called once a result lands, so the caller can re-fetch the turns.
  final void Function() onAnswered;

  StreamSubscription<SseEvent>? _subscription;

  /// What the replies of this page's sends did, by the agent turn's id: the
  /// cards under them (A13 D6). Kept in memory, as the phone keeps them:
  /// personal-agent does not serve them with the turns.
  final _actionsByEvent = <String, List<AgentAction>>{};

  /// The current send state, read without listening (for tests and callers).
  ChatSendState get currentState => state;

  /// The actions of the reply [eventId], or none.
  List<AgentAction> actionsOf(String eventId) =>
      _actionsByEvent[eventId] ?? const [];

  /// The actions of the last reply, until the next send.
  List<AgentAction> lastActions = const [];

  void _keepActions(String data) {
    try {
      final result =
          ChatResult.fromMap(jsonDecode(data) as Map<String, dynamic>);
      final id = result.agentEventId;
      if (id != null && result.actions.isNotEmpty) {
        _actionsByEvent[id] = result.actions;
      }
      lastActions = result.actions;
    } on Object {
      // A result without the frame's fields still lands as turns.
    }
  }

  UtteranceSubject _subjectOf(Conversation c) {
    if (c.subject == 'diet') return UtteranceSubject.diet;
    if (c.subject == 'matter' && c.matterId != null) {
      return UtteranceSubject.matter(c.matterId!);
    }
    return UtteranceSubject.day;
  }

  /// Sends [text] as the next turn of [conversation]. No-op when empty or while
  /// another send is in flight.
  void send(Conversation conversation, String text) {
    final content = text.trim();
    if (content.isEmpty || state is ChatSending) return;

    state = ChatSending(pending: content);
    lastActions = const [];
    final key = '${DateTime.now().microsecondsSinceEpoch}';
    var answered = false;

    _subscription?.cancel();
    _subscription = _repository
        .streamChat(
          sessionId: conversation.sessionId,
          content: content,
          idempotencyKey: key,
          subject: _subjectOf(conversation).toJson(),
        )
        .listen(
      (event) {
        switch (event.event) {
          case 'tool_use':
            state = ChatSending(pending: content, progress: 'Agent pracuje…');
          case 'result':
            answered = true;
            _keepActions(event.data);
            onAnswered();
            if (mounted) state = const ChatIdle();
          case 'error':
            state = ChatSendError(
                message: _errorMessage(event.data), pending: content);
        }
      },
      onError: (Object e) {
        if (mounted) {
          state = ChatSendError(message: _errorMessage('$e'), pending: content);
        }
      },
      onDone: () {
        if (mounted && !answered && state is ChatSending) {
          state = const ChatIdle();
        }
      },
      cancelOnError: true,
    );
  }

  String _errorMessage(String data) {
    try {
      final json = jsonDecode(data);
      if (json is Map && json['error'] is String) return json['error'] as String;
    } catch (_) {
      // not JSON; fall through
    }
    return data.isEmpty ? 'Nie udało się wysłać wiadomości.' : data;
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

/// One send-controller per conversation, keyed by its id.
final conversationChatControllerProvider = StateNotifierProvider.autoDispose
    .family<ConversationChatController, ChatSendState, String>(
        (ref, conversationId) {
  return ConversationChatController(
    ref.watch(chatRepositoryProvider),
    onAnswered: () {
      ref.invalidate(conversationEventsProvider(conversationId));
      // A reply may have proposed a purchase (A12 D3).
      ref
          .read(conversationProposalsControllerProvider(conversationId)
              .notifier)
          .load();
    },
  );
});
