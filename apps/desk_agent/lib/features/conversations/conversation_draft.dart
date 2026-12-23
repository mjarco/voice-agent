import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/matters/data/api_matters_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// A conversation the owner opens but has not started (A15 D1): the subject it
/// will be held in, and the matter's title for its header. Its first message
/// starts it in personal-agent, as on the phone (`/conversation/new`).
class ConversationDraft {
  const ConversationDraft({
    required this.subject,
    this.matterTitle,
    this.text = '',
  });

  /// General (PA's day subject), Jedzenie or a matter (ADR-NET-008).
  final UtteranceSubject subject;

  /// The matter's title, when [subject] is a matter.
  final String? matterTitle;

  /// What the field holds when the thread opens, for the owner to complete
  /// and send (A23: the line naming a commitment). Nothing is sent by itself.
  final String text;

  static const day = ConversationDraft(subject: UtteranceSubject.day);
  static const diet = ConversationDraft(subject: UtteranceSubject.diet);
}

/// The line under a thread's title saying what it is held on.
String subjectLine({required UtteranceSubject subject, String? matterTitle}) {
  if (subject.isDiet) return 'Jedzenie';
  if (subject.matterId != null) {
    final t = matterTitle?.trim() ?? '';
    return t.isEmpty ? 'Sprawa' : 'Sprawa: $t';
  }
  // PA's day subject is the general one: any topic, every tool (A18 D4).
  return 'Ogólna';
}

/// The subject a conversation was held in, as the chat route takes it.
UtteranceSubject subjectOf(Conversation c) {
  if (c.subject == 'diet') return UtteranceSubject.diet;
  if (c.subject == 'matter' && c.matterId != null) {
    return UtteranceSubject.matter(c.matterId!);
  }
  return UtteranceSubject.day;
}

/// The same line for a conversation PA already holds.
String conversationSubjectLine(Conversation c) =>
    subjectLine(subject: subjectOf(c), matterTitle: c.matterTitle);

/// The matters a new conversation can be held on: every current one but the
/// closed (`GET /matters`). Read from `pa_core` here, since features do not
/// import each other.
final conversationMattersProvider =
    FutureProvider.autoDispose<List<MatterSummary>>((ref) async {
      final all = await ApiMattersRepository(
        ref.watch(apiClientProvider),
      ).fetchMatters();
      return [
        for (final m in all)
          if (m.status != MatterStatus.closed &&
              m.status != MatterStatus.proposed)
            m,
      ];
    });
