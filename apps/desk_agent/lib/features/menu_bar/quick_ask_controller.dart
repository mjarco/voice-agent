import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:uuid/uuid.dart';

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
/// [question] is its first message.
class QuickAnswered extends QuickAskState {
  const QuickAnswered({
    required this.reply,
    required this.conversationId,
    this.sessionId = '',
    this.question = '',
  });
  final String reply;
  final String conversationId;
  final String sessionId;
  final String question;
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
  StreamSubscription<SseEvent>? _subscription;

  QuickAskState get currentState => state;

  /// The ask in flight, for [stop].
  String? _sessionId;
  String? _key;

  /// Stops the answer in flight (A15 D2): the stream is let go, PA rolls the
  /// turn back (`POST /chat/cancel`), and the question goes back into the
  /// field as an error would put it.
  Future<void> stop() async {
    final current = state;
    final sessionId = _sessionId;
    final key = _key;
    if (current is! QuickSending || sessionId == null || key == null) return;
    // Not awaited: the stream's cancel may settle only when the request ends.
    unawaited(_subscription?.cancel());
    _subscription = null;
    if (mounted) {
      state = QuickAskError(message: 'Zatrzymane.', pending: current.pending);
    }
    try {
      await _repository.cancelChat(sessionId: sessionId, idempotencyKey: key);
    } catch (_) {
      // PA may not know the turn yet; nothing to undo then.
    }
  }

  void ask(String text) {
    final content = text.trim();
    if (content.isEmpty || state is QuickSending) return;
    state = QuickSending(pending: content);

    final sessionId = const Uuid().v4();
    final idempotencyKey = const Uuid().v4();
    _sessionId = sessionId;
    _key = idempotencyKey;

    _subscription?.cancel();
    _subscription = _repository
        .streamChat(
          sessionId: sessionId,
          content: content,
          idempotencyKey: idempotencyKey,
          subject: UtteranceSubject.day.toJson(),
        )
        .listen(
      (event) {
        switch (event.event) {
          case 'tool_use':
            state = QuickSending(pending: content, progress: 'Agent pracuje…');
          case 'result':
            try {
              final result = ChatResult.fromMap(
                  jsonDecode(event.data) as Map<String, dynamic>);
              if (mounted) {
                state = QuickAnswered(
                  reply: result.reply,
                  conversationId: result.conversationId,
                  sessionId: sessionId,
                  question: content,
                );
              }
            } catch (_) {
              if (mounted) state = const QuickIdle();
            }
          case 'error':
            state = QuickAskError(
                message: _errorMessage(event.data), pending: content);
        }
      },
      onError: (Object e) {
        if (mounted) {
          state =
              QuickAskError(message: _errorMessage('$e'), pending: content);
        }
      },
      onDone: () {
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
    _subscription?.cancel();
    super.dispose();
  }
}

/// The popover's quick-ask controller. autoDispose: a fresh question each time
/// the popover is opened and closed.
final quickAskControllerProvider =
    StateNotifierProvider.autoDispose<QuickAskController, QuickAskState>((ref) {
  return QuickAskController(ref.watch(chatRepositoryProvider));
});
