import 'dart:async';

import 'package:pa_core/core/network/sse_client.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';

/// One chat turn the owner stopped (A15 D2, D4). PA keeps the owner's message
/// at once and the agent's reply only when its run ends, and the run goes on
/// after the client lets go of the stream. A rollback (`POST /chat/cancel`)
/// sent at the stop would remove the message but leave the reply that lands
/// later on its own; so the rollback waits for the stream to end — with the
/// reply, an error, or the stream closing — and then removes both.
///
/// Shared by the thread and the popover's quick ask; in core so the two
/// features need not import each other.
class StoppedTurn {
  StoppedTurn({
    required this.repository,
    required this.sessionId,
    required this.idempotencyKey,
    this.onRolledBack,
  });

  final ChatRepository repository;
  final String sessionId;
  final String idempotencyKey;

  /// Called once PA has been asked to roll the turn back (whatever it said).
  final void Function()? onRolledBack;

  bool _ended = false;

  /// Whether the rollback has been sent.
  bool get ended => _ended;

  /// The stopped turn's stream ended: roll the turn back, once.
  Future<void> streamEnded() async {
    if (_ended) return;
    _ended = true;
    try {
      await repository.cancelChat(
          sessionId: sessionId, idempotencyKey: idempotencyKey);
    } catch (_) {
      // PA may not know the turn (it never got it); nothing to undo then.
    }
    onRolledBack?.call();
  }
}

/// One sent chat turn: its session, idempotency key and stream, and the stop
/// that waits for the stream's end once the owner stopped it. Each send has
/// its own, so a stopped turn's late events never touch a later one.
class ChatTurn {
  ChatTurn({required this.sessionId, required this.key});

  final String sessionId;
  final String key;
  StreamSubscription<SseEvent>? subscription;
  StoppedTurn? stopped;

  /// Lets go of the stream, unless the turn was stopped: a stopped turn's
  /// stream runs on so its rollback is sent when it ends.
  void cancelUnlessStopped() {
    if (stopped == null) subscription?.cancel();
  }
}
