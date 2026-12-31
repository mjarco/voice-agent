import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/files/domain/files_repository.dart'
    show FileNotFoundException;
import 'package:pa_core/features/matters/domain/matters_repository.dart'
    show MatterNotFoundException;
import 'package:pa_core/features/routines/domain/routines_repository.dart'
    show RoutineNotFoundException;

import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/agenda/routines/routines_screen.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversation_draft.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/menu_screen.dart';
import 'package:desk_agent/features/diet/recipes_screen.dart';
import 'package:desk_agent/features/diet/target_screen.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';

/// The page a [PageRequest] names (Z2 D2), built at app level, which may
/// import every feature: a page asked for across features, one opened again
/// after a restart, a tab's page brought back with ⌘⇧T or ⌘]. The switch is
/// exhaustive, so a new kind of page cannot be left out.
Widget buildDeskPage(PageRequest request) => switch (request) {
  MatterPageRequest(:final matterId, :final startTalk, :final taskId) =>
    MatterPage(matterId: matterId, startTalk: startTalk, taskId: taskId),
  TalkPageRequest(
    :final text,
    :final matterId,
    :final matterTitle,
    :final diet,
  ) =>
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
  RoutinePageRequest(:final routineId, :final fromMatterId, :final edit) =>
    RoutineDetailScreen(
      routineId: routineId,
      fromMatterId: fromMatterId,
      edit: edit,
    ),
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

/// The route of [request]'s page. A [kept] one (a tab kept over a restart or
/// brought back by ⇧⌘T) leaves for its section's first screen when its thing
/// is gone (Z2 D9).
Route<void> deskRouteFor(PageRequest request, {bool kept = false}) =>
    deskPageRoute<void>(
      request,
      (_) => kept
          ? _KeptPage(request: request, child: buildDeskPage(request))
          : buildDeskPage(request),
    );

/// A kept page that watches whether its thing is still there: a matter or
/// a routine PA answers 404 for, a folder or file gone, a recipe no longer
/// on PA's list (the recipe page reads it from there). Once gone, the tab goes back to the section's first screen
/// and says so. A page that failed to load for another reason (PA down)
/// stays, with its own error and retry.
class _KeptPage extends ConsumerStatefulWidget {
  const _KeptPage({required this.request, required this.child});

  final PageRequest request;
  final Widget child;

  @override
  ConsumerState<_KeptPage> createState() => _KeptPageState();
}

class _KeptPageState extends ConsumerState<_KeptPage> {
  var _left = false;

  /// What is gone, in words ("tej sprawy"); null while it is there or not
  /// known yet.
  String? _gone() {
    switch (widget.request) {
      case MatterPageRequest(:final matterId):
        final e = ref.watch(matterDetailProvider(matterId)).error;
        return e is MatterNotFoundException ? 'tej sprawy' : null;
      case RoutinePageRequest(:final routineId):
        final e = ref.watch(routineDetailProvider(routineId)).error;
        return e is RoutineNotFoundException ? 'tej rutyny' : null;
      case RecipePageRequest(:final id):
        final list = ref.watch(ownMealsProvider).valueOrNull;
        return list != null && !list.any((m) => m.id == id)
            ? 'tego przepisu'
            : null;
      case FolderPageRequest(:final path) when path.isNotEmpty:
        final e = ref.watch(folderListingProvider(path)).error;
        return e is FileNotFoundException ? 'tego folderu' : null;
      case FilePageRequest(:final path):
        final cut = path.lastIndexOf('/');
        final folder = cut < 0 ? '' : path.substring(0, cut);
        final name = path.substring(cut + 1);
        final listing = ref.watch(folderListingProvider(folder));
        final gone =
            listing.error is FileNotFoundException ||
            (listing.valueOrNull?.entries.every((e) => e.name != name) ??
                false);
        return gone ? 'tego pliku' : null;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final gone = _gone();
    if (gone != null && !_left) {
      _left = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) fallBackToSection(context, ref, what: gone);
      });
    }
    return widget.child;
  }
}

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
