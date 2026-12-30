import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

/// A page of the window, written down as data (Z2 D2): every page a section
/// opens beside the rail is one of these, so a tab can keep its pages over a
/// restart and open them again (ADR-ARCH-021). What is only for the moment
/// (a first message to send, the object a list already had, a callback) is
/// not written down: [toJson] keeps what rebuilds the page.
///
/// A page one section asks to open that another feature builds (A23) goes
/// through [requestPage]: the shell (app level, which may import every
/// feature) takes the request and pushes the page onto the shown section's
/// navigator (A18 D1), so it opens beside the rail and Back returns to the
/// row it came from. A feature's own page goes through [pushDeskPage]. In
/// core so the sections need not import each other.
@immutable
sealed class PageRequest {
  const PageRequest({this.onClosed});

  /// Called when the page is closed with Back, to read the section again. Not
  /// called when the owner switches sections instead: the section's navigator
  /// is dropped then, and the section comes back fresh anyway.
  final VoidCallback? onClosed;

  /// The kind of page, as [toJson] writes it.
  String get kind;

  /// Whether the page does something on opening that its [lasting] form
  /// would not (a first message sent, a file opened for editing): such a
  /// page opens where it was asked for, never in a new tab (Z2 D10).
  bool get acts => false;

  /// What rebuilds the page, without what is only for the moment.
  Map<String, Object?> toJson() => {'kind': kind, ..._fields()};

  Map<String, Object?> _fields();

  /// The same page without what is only for the moment (a first message to
  /// send, a callback, a file's edit mode): what ⌘] and a new tab open again,
  /// so going back to a page never sends or saves anything a second time.
  /// The objects a list had (a conversation, a recipe) stay, to show at once.
  PageRequest get lasting => switch (this) {
    ConversationPageRequest(:final conversation) => ConversationPageRequest(
      conversation,
    ),
    RecipePageRequest(:final id, :final initial) => RecipePageRequest(
      id,
      initial: initial,
    ),
    final other => PageRequest.fromJson(other.toJson()) ?? other,
  };

  /// A page written down by [toJson]; null for one this version does not
  /// know (written by a newer one, or damaged).
  static PageRequest? fromJson(Object? json) {
    if (json is! Map) return null;
    String? s(String key) {
      final v = json[key];
      return v is String && v.isNotEmpty ? v : null;
    }

    final kind = s('kind');
    return switch (kind) {
      'matter' when s('id') != null => MatterPageRequest(
        s('id')!,
        taskId: s('task'),
      ),
      'talk' => TalkPageRequest(
        text: s('text') ?? '',
        matterId: s('matter'),
        matterTitle: s('title'),
        diet: json['diet'] == true,
      ),
      'conversation' when s('id') != null => ConversationByIdPageRequest(
        s('id')!,
      ),
      'routine' when s('id') != null => RoutinePageRequest(
        s('id')!,
        fromMatterId: s('from'),
      ),
      'routines' => const RoutinesPageRequest(),
      'menu' => const MenuPageRequest(),
      'recipes' => const RecipesPageRequest(),
      'recipe' when s('id') != null => RecipePageRequest(s('id')!),
      'target' => const TargetPageRequest(),
      'folder' when json['path'] is String => FolderPageRequest(
        json['path'] as String,
      ),
      'file' when s('path') != null => FilePageRequest(s('path')!),
      'settings' => const SettingsPageRequest(),
      _ => null,
    };
  }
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

  @override
  bool get acts => startTalk != null;

  /// A first message the page's chat box sends at once (A34 D2: a
  /// triage's talk is held in the matter's own chat); null starts nothing.
  /// Not written down: a restart must not send it again.
  final String? startTalk;

  /// The routine whose row the cursor stands on as the page opens (A34 D3:
  /// the matter of a commitment, shown with that task chosen).
  final String? taskId;

  @override
  String get kind => 'matter';

  @override
  Map<String, Object?> _fields() => {'id': matterId, 'task': ?taskId};
}

/// A new conversation, not started yet, with [text] in its field for the
/// owner to complete: in the matter [matterId] when there is one, on the
/// diet when [diet], else general ("Ogólna").
class TalkPageRequest extends PageRequest {
  const TalkPageRequest({
    this.text = '',
    this.matterId,
    this.matterTitle,
    this.diet = false,
    super.onClosed,
  });

  final String text;
  final String? matterId;
  final String? matterTitle;

  /// Held on Jedzenie (Rozmowy's "Nowa" → Jedzenie).
  final bool diet;

  @override
  String get kind => 'talk';

  @override
  Map<String, Object?> _fields() => {
    if (text.isNotEmpty) 'text': text,
    'matter': ?matterId,
    'title': ?matterTitle,
    if (diet) 'diet': true,
  };
}

/// A conversation PA already holds, to go on with it in its thread (A19:
/// "Rozmawiaj dalej" under Jedzenie's answer).
class ConversationPageRequest extends PageRequest {
  const ConversationPageRequest(this.conversation, {super.onClosed});

  final Conversation conversation;

  @override
  String get kind => 'conversation';

  @override
  Map<String, Object?> _fields() => {'id': conversation.conversationId};
}

/// A conversation known by its id only: a [ConversationPageRequest] read
/// back after a restart. The page reads the conversation from PA first.
class ConversationByIdPageRequest extends PageRequest {
  const ConversationByIdPageRequest(this.conversationId, {super.onClosed});

  final String conversationId;

  @override
  String get kind => 'conversation';

  @override
  Map<String, Object?> _fields() => {'id': conversationId};
}

/// The page of the routine [routineId] (A24 D4: Enter on a task of Dziś).
class RoutinePageRequest extends PageRequest {
  const RoutinePageRequest(
    this.routineId, {
    this.fromMatterId,
    this.edit = false,
    super.onClosed,
  });

  final String routineId;

  /// Opens for editing (E on its row, Z7 D1); not written down: a restart
  /// opens it to read.
  final bool edit;

  @override
  bool get acts => edit;

  /// The matter whose page opened it (A34 D3): the routine's link to that
  /// matter goes back to the page instead of opening it again.
  final String? fromMatterId;

  @override
  String get kind => 'routine';

  @override
  Map<String, Object?> _fields() => {'id': routineId, 'from': ?fromMatterId};
}

/// Agenda's list of every routine ("Rutyny").
class RoutinesPageRequest extends PageRequest {
  const RoutinesPageRequest({super.onClosed});

  @override
  String get kind => 'routines';

  @override
  Map<String, Object?> _fields() => const {};
}

/// Jedzenie's menu of the coming days ("Jadłospis").
class MenuPageRequest extends PageRequest {
  const MenuPageRequest({super.onClosed});

  @override
  String get kind => 'menu';

  @override
  Map<String, Object?> _fields() => const {};
}

/// Jedzenie's own recipes ("Przepisy").
class RecipesPageRequest extends PageRequest {
  const RecipesPageRequest({super.onClosed});

  @override
  String get kind => 'recipes';

  @override
  Map<String, Object?> _fields() => const {};
}

/// One recipe, [id]; [initial] is what the list had, shown until the
/// recipes are read (not written down).
class RecipePageRequest extends PageRequest {
  const RecipePageRequest(this.id, {this.initial, super.onClosed});

  final String id;
  final DietOwnMeal? initial;

  @override
  String get kind => 'recipe';

  @override
  Map<String, Object?> _fields() => {'id': id};
}

/// Jedzenie's target of the day ("Cel").
class TargetPageRequest extends PageRequest {
  const TargetPageRequest({super.onClosed});

  @override
  String get kind => 'target';

  @override
  Map<String, Object?> _fields() => const {};
}

/// A folder of the file tree, [path] (`''` is the top).
class FolderPageRequest extends PageRequest {
  const FolderPageRequest(this.path, {super.onClosed});

  final String path;

  @override
  String get kind => 'folder';

  @override
  Map<String, Object?> _fields() => {'path': path};
}

/// A file of the tree, [path]; [edit] opens it in its editor (not written
/// down: after a restart the file opens to read).
class FilePageRequest extends PageRequest {
  const FilePageRequest(this.path, {this.edit = false, super.onClosed});

  final String path;
  final bool edit;

  @override
  bool get acts => edit;

  @override
  String get kind => 'file';

  @override
  Map<String, Object?> _fields() => {'path': path};
}

/// Settings, beside the rail (A18 D1).
class SettingsPageRequest extends PageRequest {
  const SettingsPageRequest({super.onClosed});

  @override
  String get kind => 'settings';

  @override
  Map<String, Object?> _fields() => const {};
}

final pageRequestProvider = StateProvider<PageRequest?>((ref) => null);

/// Asks the shell to open [request] beside the rail.
void requestPage(WidgetRef ref, PageRequest request) {
  ref.read(pageRequestProvider.notifier).state = request;
}

/// The route of a page of the window: [request] rides in its settings, so
/// the tab knows which pages it holds (Z2 D2).
Route<T> deskPageRoute<T>(PageRequest request, WidgetBuilder builder) =>
    DeskPageRoute<T>(request, builder);

/// The route of a page of the window. Its [request] may change while the
/// page is open: a new conversation's draft becomes the conversation once
/// PA names it ([renameDeskPage]), so the tab keeps the thread.
class DeskPageRoute<T> extends MaterialPageRoute<T> {
  DeskPageRoute(this.request, WidgetBuilder builder)
    : super(
        settings: RouteSettings(name: request.kind, arguments: request),
        builder: builder,
      );

  PageRequest request;
}

/// The page of [context] is from now on [request] (a draft named by PA):
/// what the tab keeps, names and opens again. Returns true when the page
/// is a page of the window.
bool renameDeskPage(BuildContext context, PageRequest request) {
  final route = ModalRoute.of(context);
  if (route is! DeskPageRoute) return false;
  route.request = request;
  return true;
}

/// The page [request] of a feature's own, built by [builder], pushed on the
/// navigator of [context] (or [navigator], when [context] sits outside it);
/// completes when the page is closed. Asked for by a ⌘-click or ⌘↩, it
/// opens in a new tab instead and completes at once (Z2 D10).
Future<T?> pushDeskPage<T>(
  BuildContext context,
  PageRequest request,
  WidgetBuilder builder, {
  NavigatorState? navigator,
}) {
  final arm = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(newTabArmProvider);
  if (arm.divert(request)) return Future.value();
  return (navigator ?? Navigator.of(context)).push<T>(
    deskPageRoute<T>(request, builder),
  );
}

/// "The next page opens in a new tab" (Z2 D10): armed by a click with ⌘
/// held and by ⌘↩ on a row, for the page that click or key opens; taken by
/// [pushDeskPage] and the shell's page request. One for the window.
class NewTabArm {
  bool _armed = false;

  /// Opens a page in a new tab: set by the window's tabs.
  void Function(PageRequest request)? opener;

  bool get armed => _armed;

  void arm() => _armed = true;

  void disarm() => _armed = false;

  /// Runs [opens] with the arm set, so a page it opens at once goes to a
  /// new tab.
  void during(void Function() opens) {
    _armed = true;
    try {
      opens();
    } finally {
      _armed = false;
    }
  }

  /// True when [request] went to a new tab.
  bool divert(PageRequest request) {
    final open = opener;
    if (!_armed || open == null) return false;
    _armed = false;
    if (request.acts) return false;
    open(request);
    return true;
  }
}

final newTabArmProvider = Provider<NewTabArm>((ref) => NewTabArm());

/// The page request a route was pushed with, null for a route that is not a
/// page of the window (a form, a dialog).
PageRequest? pageRequestOf(Route<Object?>? route) {
  if (route is DeskPageRoute) return route.request;
  final args = route?.settings.arguments;
  return args is PageRequest ? args : null;
}
