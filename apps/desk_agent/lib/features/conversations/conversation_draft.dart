import 'package:flutter/material.dart' show IconData, Icons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/matters/data/api_matters_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';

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

/// What a talk is held on, for its row and the thread beside it (Z13): the
/// matter's name, "Jedzenie", or its first words when it is on anything.
String talkName(Conversation c) {
  final matter = c.matterTitle?.trim() ?? '';
  if (c.onMatter && matter.isNotEmpty) return matter;
  if (c.subject == 'diet') return 'Jedzenie';
  return conversationTitle(c);
}

/// The line under [talkName]: the kind of talk, and its first words when the
/// name does not say them.
String talkLine(Conversation c) {
  final title = conversationTitle(c);
  final said = (c.firstMessagePreview ?? '').trim().isNotEmpty;
  return [
    if (c.subject == 'matter') 'Sprawa' else if (c.subject != 'diet') 'Ogólna',
    if (c.channel == 'voice') 'głosem',
    if (said && talkName(c) != title) title,
  ].join(' · ');
}

/// The kind of signal a talk is drawn with: a matter's, food's, any other's.
String talkKind(Conversation c) => switch (c.subject) {
  'matter' => 'errand',
  'diet' => 'ongoing',
  _ => '',
};

IconData talkIcon(Conversation c) => switch (c.subject) {
  'matter' => Icons.topic_outlined,
  'diet' => Icons.restaurant_outlined,
  _ when c.channel == 'voice' => Icons.mic_none,
  _ => Icons.forum_outlined,
};
