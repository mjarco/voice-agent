import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';

/// A page one section asks to open that another feature builds (A23): a
/// matter's page from Agenda or Dziś, a conversation about a commitment, a
/// conversation to go on with (A19). The
/// shell (app level, which may import every feature) takes the request and
/// pushes the page onto the shown section's navigator (A18 D1), so it opens
/// beside the rail and Back returns to the row it came from. In core so the
/// sections need not import each other.
@immutable
sealed class PageRequest {
  const PageRequest({this.onClosed});

  /// Called when the page is closed with Back, to read the section again. Not
  /// called when the owner switches sections instead: the section's navigator
  /// is dropped then, and the section comes back fresh anyway.
  final VoidCallback? onClosed;
}

/// The page of the matter [matterId].
class MatterPageRequest extends PageRequest {
  const MatterPageRequest(
    this.matterId, {
    this.startTalk,
    this.taskId,
    super.onClosed,
  });

  final String matterId;

  /// A first message the page's chat box sends at once (A34 D2: a
  /// triage's talk is held in the matter's own chat); null starts nothing.
  final String? startTalk;

  /// The routine whose row the cursor stands on as the page opens (A34 D3:
  /// the matter of a commitment, shown with that task chosen).
  final String? taskId;
}

/// A new conversation, not started yet, with [text] in its field for the
/// owner to complete: in the matter [matterId] when there is one, else
/// general ("Ogólna").
class TalkPageRequest extends PageRequest {
  const TalkPageRequest({
    required this.text,
    this.matterId,
    this.matterTitle,
    super.onClosed,
  });

  final String text;
  final String? matterId;
  final String? matterTitle;
}

/// A conversation PA already holds, to go on with it in its thread (A19:
/// "Rozmawiaj dalej" under Jedzenie's answer).
class ConversationPageRequest extends PageRequest {
  const ConversationPageRequest(this.conversation, {super.onClosed});

  final Conversation conversation;
}

/// The page of the routine [routineId] (A24 D4: Enter on a task of Dziś).
class RoutinePageRequest extends PageRequest {
  const RoutinePageRequest(this.routineId, {this.fromMatterId, super.onClosed});

  final String routineId;

  /// The matter whose page opened it (A34 D3): the routine's link to that
  /// matter goes back to the page instead of opening it again.
  final String? fromMatterId;
}

final pageRequestProvider = StateProvider<PageRequest?>((ref) => null);

/// Asks the shell to open [request] beside the rail.
void requestPage(WidgetRef ref, PageRequest request) {
  ref.read(pageRequestProvider.notifier).state = request;
}
