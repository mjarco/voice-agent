import 'dart:convert';

import 'package:flutter/widgets.dart'
    show TextEditingController, TextEditingValue, TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agent_action.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:uuid/uuid.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/mentions/linking_api_client.dart';
import 'package:desk_agent/core/stopped_turn.dart';
import 'package:desk_agent/features/conversations/conversation_draft.dart';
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

/// The owner stopped the answer (A15 D2): PA was asked to forget the turn, and
/// the typed [pending] text goes back into the field.
class ChatStopped extends ChatSendState {
  const ChatStopped({required this.pending});
  final String pending;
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
/// the agent's reply appear from the canonical event list. A3 D16. A15 D1: the
/// conversation may not exist yet — the first turn of a new session creates
/// it, and the result names it ([conversationId]).
class ConversationChatController extends StateNotifier<ChatSendState> {
  ConversationChatController(
    this._repository, {
    required this.onAnswered,
    this.links,
  })
      : super(const ChatIdle());

  final ChatRepository _repository;

  /// Called once a result lands, with the conversation PA answered in (null
  /// when the frame does not name it), so the caller can re-fetch the turns.
  final void Function(String? conversationId) onAnswered;

  /// Keeps the links of the owner's message once PA has it.
  final LinkingApiClient? links;
  List<PickedMention> _picks = const [];

  void _returnPicks() {
    links?.picked.putBack(_picks);
    _picks = const [];
  }

  /// The turn last sent; its stream may still run.
  ChatTurn? _turn;

  /// The conversation the last result named; for a new conversation, the id
  /// PA gave it on the first turn.
  String? conversationId;

  /// What the replies of this page's sends did, by the agent turn's id: the
  /// cards under them (A13 D6). Kept in memory, as the phone keeps them:
  /// personal-agent does not serve them with the turns.
  final _actionsByEvent = <String, List<AgentAction>>{};

  /// The current send state, read without listening (for tests and callers).
  ChatSendState get currentState => state;

  /// Puts the words of the turn last sent back where they were typed.
  void Function(String pending)? _giveBack;

  void _fail(String message, String pending) {
    _returnPicks();
    if (!mounted) return;
    _giveBack?.call(pending);
    state = ChatSendError(message: message, pending: pending);
  }

  /// The owner was told of the failed send.
  void errorTold() {
    if (mounted && state is ChatSendError) state = const ChatIdle();
  }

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

  /// Sends [text] as the next turn of [conversation]. No-op when empty or while
  /// another send is in flight.
  void send(Conversation conversation, String text) => sendTo(
        sessionId: conversation.sessionId,
        subject: subjectOf(conversation),
        text: text,
      );

  /// Sends [text] into the session [sessionId] held on [subject]; a session PA
  /// does not know yet starts a new conversation. [giveBack] gets the words
  /// when the send fails or is stopped, whatever is shown by then. [typed] is
  /// what the owner wrote, when [text] says more.
  void sendTo({
    required String sessionId,
    required UtteranceSubject subject,
    required String text,
    void Function(String pending)? giveBack,
    String? typed,
  }) {
    final content = text.trim();
    if (content.isEmpty || state is ChatSending) return;

    _giveBack = giveBack;
    final picks = links?.picked.take([typed ?? text]) ?? const [];
    _picks = picks;
    state = ChatSending(pending: content);
    lastActions = const [];
    // A stopped turn's stream is left to run (see [stop]); any other is cut.
    _turn?.cancelUnlessStopped();
    final turn = ChatTurn(sessionId: sessionId, key: const Uuid().v4());
    _turn = turn;
    var answered = false;

    turn.subscription = _repository
        .streamChat(
          sessionId: sessionId,
          content: content,
          idempotencyKey: turn.key,
          subject: subject.toJson(),
        )
        .listen(
      (event) {
        // A stopped turn's events only end it (A15 D4).
        final stopped = turn.stopped;
        if (stopped != null) {
          if (event.event == 'result' || event.event == 'error') {
            stopped.streamEnded();
          }
          return;
        }
        switch (event.event) {
          case 'tool_use':
            if (mounted) {
              state =
                  ChatSending(pending: content, progress: 'Agent pracuje…');
            }
          case 'result':
            answered = true;
            _keepActions(event.data);
            final id = _conversationIdOf(event.data);
            if (id != null) {
              conversationId = id;
              links?.keep(MentionRef(MentionRef.conversation, id), picks);
            }
            onAnswered(id);
            if (mounted) state = const ChatIdle();
          case 'error':
            _fail(_errorMessage(event.data), content);
        }
      },
      onError: (Object e) {
        final stopped = turn.stopped;
        if (stopped != null) {
          stopped.streamEnded();
          return;
        }
        _fail(_errorMessage('$e'), content);
      },
      onDone: () {
        final stopped = turn.stopped;
        if (stopped != null) {
          stopped.streamEnded();
          return;
        }
        if (mounted && !answered && state is ChatSending) {
          state = const ChatIdle();
        }
      },
      cancelOnError: true,
    );
  }

  /// Stops the answer in flight: the thread is free at once and the typed
  /// text goes back into the field; PA is asked to roll the turn back
  /// (`POST /chat/cancel`) when its run ends, which removes the owner's
  /// message and the reply (A15 D2, D4). Then [onStopped] lets the caller
  /// re-read the turns. No-op when nothing is in flight.
  void stop({void Function()? onStopped}) {
    final current = state;
    final turn = _turn;
    if (current is! ChatSending || turn == null || turn.stopped != null) {
      return;
    }
    turn.stopped = StoppedTurn(
      repository: _repository,
      sessionId: turn.sessionId,
      idempotencyKey: turn.key,
      onRolledBack: onStopped,
    );
    _returnPicks();
    _giveBack?.call(current.pending);
    state = ChatStopped(pending: current.pending);
  }

  String? _conversationIdOf(String data) {
    try {
      final json = jsonDecode(data);
      if (json is Map && json['conversation_id'] is String) {
        return json['conversation_id'] as String;
      }
    } catch (_) {
      // not JSON; the caller re-reads what it has
    }
    return null;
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
    // A stopped turn's stream runs on, so its rollback is still sent.
    _turn?.cancelUnlessStopped();
    super.dispose();
  }
}

/// What is typed for the conversation [String] and not sent yet: one text
/// for the thread beside the list and for its own page, kept while the owner
/// goes to another talk or narrows the window (Z13).
final talkTextProvider = Provider.family<TextEditingController, String>((
  ref,
  id,
) {
  final text = TextEditingController();
  ref.onDispose(text.dispose);
  return text;
});

/// Puts [pending] back into [field] before what was typed meanwhile, so
/// neither is lost.
void giveTextBack(TextEditingController field, String pending) {
  final typed = field.text;
  final text = typed.trim().isEmpty ? pending : '$pending\n$typed';
  field.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

/// One send-controller per thread, keyed by the conversation's id, or by
/// `new:<session id>` for a conversation not yet started (A15 D1).
final conversationChatControllerProvider = StateNotifierProvider.autoDispose
    .family<ConversationChatController, ChatSendState, String>((ref, key) {
  final controller = ConversationChatController(
    ref.watch(chatRepositoryProvider),
    links: switch (ref.watch(apiClientProvider)) {
      final LinkingApiClient api => api,
      _ => null,
    },
    onAnswered: (id) {
      final conversation = id ?? key;
      ref.invalidate(conversationEventsProvider(conversation));
      ref.invalidate(conversationsProvider);
      // A reply may have proposed a purchase (A12 D3); a thread not started
      // yet has no proposals to read.
      if (!conversation.startsWith('new:')) {
        ref
            .read(conversationProposalsControllerProvider(conversation)
                .notifier)
            .load();
      }
    },
  );
  if (!key.startsWith('new:')) {
    // An answer goes on when the owner chooses another talk of the list
    // (Z13); a failure waits until its talk is shown and tells it.
    KeepAliveLink? kept;
    controller.addListener((state) {
      if (state is ChatSending || state is ChatSendError) {
        kept ??= ref.keepAlive();
        return;
      }
      kept?.close();
      kept = null;
    }, fireImmediately: false);
  }
  return controller;
});
