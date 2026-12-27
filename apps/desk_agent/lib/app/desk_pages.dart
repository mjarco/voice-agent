import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';

import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routines_screen.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversation_draft.dart';
import 'package:desk_agent/features/diet/menu_screen.dart';
import 'package:desk_agent/features/diet/recipes_screen.dart';
import 'package:desk_agent/features/diet/target_screen.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';

/// The page a [PageRequest] names (Z2 D2), built at app level, which may
/// import every feature: a page asked for across features, one opened again
/// after a restart, a tab's page brought back with ⌘⇧T or ⌘]. The switch is
/// exhaustive, so a new kind of page cannot be left out.
Widget buildDeskPage(PageRequest request) => switch (request) {
  MatterPageRequest(:final matterId, :final startTalk, :final taskId) =>
    MatterPage(matterId: matterId, startTalk: startTalk, taskId: taskId),
  TalkPageRequest(:final text, :final matterId, :final matterTitle, :final diet) =>
    ConversationDetailScreen.draft(
      draft: ConversationDraft(
        subject: diet
            ? UtteranceSubject.diet
            : matterId == null
            ? UtteranceSubject.day
            : UtteranceSubject.matter(matterId),
        matterTitle: matterTitle,
        text: text,
      ),
    ),
  ConversationPageRequest(:final conversation) => ConversationDetailScreen(
    conversation: conversation,
  ),
  ConversationByIdPageRequest(:final conversationId) => _ConversationById(
    conversationId,
  ),
  RoutinePageRequest(:final routineId, :final fromMatterId) =>
    RoutineDetailScreen(routineId: routineId, fromMatterId: fromMatterId),
  RoutinesPageRequest() => const RoutinesScreen(),
  MenuPageRequest() => const MenuScreen(),
  RecipesPageRequest() => const RecipesScreen(),
  RecipePageRequest(:final id, :final initial) => RecipeScreen(
    id: id,
    initial: initial,
  ),
  TargetPageRequest() => const TargetScreen(),
  FolderPageRequest(:final path) => FolderPage(path: path),
  FilePageRequest(:final path, :final edit) => FilePage(path: path, edit: edit),
  SettingsPageRequest() => const SettingsScreen(),
};

/// The route of [request]'s page.
Route<void> deskRouteFor(PageRequest request) =>
    deskPageRoute<void>(request, (_) => buildDeskPage(request));

/// A conversation known by its id (a page kept over a restart): read from
/// PA, then its thread. One PA no longer has leaves the page for the
/// section's first screen, as any page whose thing is gone (Z2 D7).
class _ConversationById extends ConsumerStatefulWidget {
  const _ConversationById(this.id);

  final String id;

  @override
  ConsumerState<_ConversationById> createState() => _ConversationByIdState();
}

class _ConversationByIdState extends ConsumerState<_ConversationById> {
  late final Future<Conversation?> _found = ref
      .read(chatRepositoryProvider)
      .getConversation(widget.id);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Conversation?>(
      future: _found,
      builder: (context, snap) {
        final c = snap.data;
        if (c != null) return ConversationDetailScreen(conversation: c);
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (!snap.hasError) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) fallBackToSection(context, ref);
          });
        }
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: Text(
              snap.hasError
                  ? 'Nie udało się wczytać rozmowy: ${snap.error}'
                  : 'Tej rozmowy już nie ma.',
            ),
          ),
        );
      },
    );
  }
}
