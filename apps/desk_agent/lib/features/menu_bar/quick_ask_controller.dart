import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agent_action.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:uuid/uuid.dart';

import 'package:desk_agent/core/stopped_turn.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

/// The state of one quick question asked from the menu-bar popover.
sealed class QuickAskState {
  const QuickAskState();
}

/// The field is ready; nothing asked yet (or the last answer was dismissed).
class QuickIdle extends QuickAskState {
  const QuickIdle();
}

/// A question is on its way. [pending] is what the owner asked; [progress] is a
/// short note while the agent works.
class QuickSending extends QuickAskState {
  const QuickSending({required this.pending, this.progress});
  final String pending;
  final String? progress;
}

/// The agent answered. [reply] is the whole reply; [conversationId] and
/// [sessionId] let the owner go on with it in Rozmowy (A15 D3), where
/// [question] is its first message; [actions] is what the turn did (a meal
/// logged has a card under the reply, A13 D6).
class QuickAnswered extends QuickAskState {
  const QuickAnswered({
    required this.reply,
    required this.conversationId,
    this.sessionId = '',
    this.question = '',
    this.actions = const [],
  });
  final String reply;
  final String conversationId;
  final String sessionId;
  final String question;
  final List<AgentAction> actions;
}

/// The ask failed; [pending] is kept so the owner can retry.
class QuickAskError extends QuickAskState {
  const QuickAskError({required this.message, required this.pending});
  final String message;
  final String pending;
}

/// Asks personal-agent one thing from the popover, in a fresh day conversation,
/// and streams the reply (`tool_use` progress, then a terminal `result` whose
/// `reply` is shown, or an `error`). The conversation lands in Rozmowy like any
/// other (A4 D4).
class QuickAskController extends StateNotifier<QuickAskState> {
  QuickAskController(this._repository) : super(const QuickIdle());

  final ChatRepository _repository;
  /// The ask last sent; its stream may still run.
  ChatTurn? _turn;

  QuickAskState get currentState => state;

  /// Stops the answer in flight (A15 D2, D4): the question goes back into the
  /// field at once, as an error would put it; PA is asked to roll the turn
  /// back (`POST /chat/cancel`) when its run ends, so neither the question nor
  /// a late reply is kept.
  void stop() {
    final current = state;
    final turn = _turn;
    if (current is! QuickSending || turn == null || turn.stopped != null) {
      return;
    }
    turn.stopped = StoppedTurn(
      repository: _repository,
      sessionId: turn.sessionId,
      idempotencyKey: turn.key,
    );
    state = QuickAskError(message: 'Zatrzymane.', pending: current.pending);
  }

  void ask(String text) {
    final content = text.trim();
    if (content.isEmpty || state is QuickSending) return;
    state = QuickSending(pending: content);

    // A stopped ask's stream is left to run until PA's run ends.
    _turn?.cancelUnlessStopped();
    final turn = ChatTurn(sessionId: const Uuid().v4(), key: const Uuid().v4());
    _turn = turn;

    turn.subscription = _repository
        .streamChat(
          sessionId: turn.sessionId,
          content: content,
          idempotencyKey: turn.key,
          subject: UtteranceSubject.day.toJson(),
        )
        .listen(
      (event) {
        // A stopped ask's events only end it (A15 D4).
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
                  QuickSending(pending: content, progress: 'Agent pracuje…');
            }
          case 'result':
            try {
              final result = ChatResult.fromMap(
                  jsonDecode(event.data) as Map<String, dynamic>);
              if (mounted) {
                state = QuickAnswered(
                  reply: result.reply,
                  conversationId: result.conversationId,
                  sessionId: turn.sessionId,
                  question: content,
                  actions: result.actions,
                );
              }
            } catch (_) {
              if (mounted) state = const QuickIdle();
            }
          case 'error':
            if (mounted) {
              state = QuickAskError(
                  message: _errorMessage(event.data), pending: content);
            }
        }
      },
      onError: (Object e) {
        final stopped = turn.stopped;
        if (stopped != null) {
          stopped.streamEnded();
          return;
        }
        if (mounted) {
          state =
              QuickAskError(message: _errorMessage('$e'), pending: content);
        }
      },
      onDone: () {
        final stopped = turn.stopped;
        if (stopped != null) {
          stopped.streamEnded();
          return;
        }
        if (mounted && state is QuickSending) state = const QuickIdle();
      },
      cancelOnError: true,
    );
  }

  /// Dismiss an answer or an error and return to an empty field.
  void reset() {
    if (mounted) state = const QuickIdle();
  }

  String _errorMessage(String data) {
    try {
      final json = jsonDecode(data);
      if (json is Map && json['error'] is String) return json['error'] as String;
    } catch (_) {
      // not JSON; fall through
    }
    return data.isEmpty ? 'Nie udało się wysłać pytania.' : data;
  }

  @override
  void dispose() {
    // A stopped ask's stream runs on, so its rollback is still sent.
    _turn?.cancelUnlessStopped();
    super.dispose();
  }
}

/// The popover's quick-ask controller. autoDispose: a fresh question each time
/// the popover is opened and closed.
final quickAskControllerProvider =
    StateNotifierProvider.autoDispose<QuickAskController, QuickAskState>((ref) {
  return QuickAskController(ref.watch(chatRepositoryProvider));
});
