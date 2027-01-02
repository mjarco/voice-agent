import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/chat_settings/domain/chat_settings_repository.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';

import 'package:desk_agent/features/common/mention_text.dart';
import 'package:desk_agent/features/common/needs.dart';
import 'package:desk_agent/features/common/row_clicks.dart';
import 'package:desk_agent/features/common/not_done.dart';
import 'package:desk_agent/features/common/chat_settings_dialog.dart';
import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/panel_sizes.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/files/owner_files_card.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/routines/routine_editor.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/matters/conversation_summary_view.dart';
import 'package:desk_agent/features/matters/matter_dialogs.dart';
import 'package:desk_agent/features/common/files/preview_card.dart';
import 'package:desk_agent/features/matters/matter_tree.dart';
import 'package:desk_agent/features/matters/matter_words.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:pa_core/core/models/field_limits.dart';

/// One matter as a place to act from (A11 D1): its state and fields on the
/// left with its agenda and what is joined to it, its history on the right.
/// Every write of the phone and the web is here, plus the title and joining
/// a routine or a pin. Pushed over the Sprawy section; Back returns to the
/// list.
class MatterPage extends ConsumerStatefulWidget {
  const MatterPage({
    super.key,
    required this.matterId,
    this.startTalk,
    this.taskId,
  });

  final String matterId;

  /// A first message the chat box sends as the page opens (A34 D2: a
  /// triage's talk, held in the matter's own chat).
  final String? startTalk;

  /// The routine whose row the cursor stands on as the page opens (A34 D3:
  /// the matter of a commitment, shown with that task chosen).
  final String? taskId;

  @override
  ConsumerState<MatterPage> createState() => _MatterPageState();
}

class _MatterPageState extends ConsumerState<MatterPage> {
  String get _id => widget.matterId;

  /// The conversations of the history shown open, by link id (A22).
  final Set<String> _open = {};

  /// Links whose thread is being looked up for "Przejdź do wątku".
  final Set<String> _finding = {};

  /// The chat box keeps its talk when the page's layout changes (A28 D7);
  /// a new key gives it a fresh one (A34 D2).
  var _chatKey = GlobalKey(debugLabel: 'matter chat');

  /// The past talk the box shows, to go on with (A34 D2); null for a new
  /// talk.
  Conversation? _boxConversation;

  /// The box's first message, sent once as it opens (A34 D2).
  late String? _boxStart = widget.startTalk;

  /// The page's key scope, whose list holds the tasks' rows (A34 D3).
  final _scopeKey = GlobalKey<ShortcutScopeState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scopeKey.currentState?.list.addListener(_cursorMoved);
      if (widget.taskId case final task?) _choose(task);
    });
  }

  @override
  void dispose() {
    _rightScroll.dispose();
    super.dispose();
  }

  // ── The preview (Z9 D2) ──────────────────────────────────────────────────

  /// The key row last chosen among the tasks and the files; it stays while
  /// the cursor goes on to Historia.
  String? _previewId;

  /// The task edited in the preview (Z10), a new key for each.
  var _editor = GlobalKey<RoutineEditorState>(debugLabel: 'task preview');

  /// The row whose preview opens with the cursor in the name (E).
  String? _editNext;

  /// The question about unsaved text is on the screen.
  bool _settling = false;

  bool get _unsaved => _editor.currentState?.dirty ?? false;

  /// The page has two columns, so a click previews; in one it opens.
  bool _twoColumns = false;

  final _rightScroll = ScrollController();

  final _clicks = RowClicks();

  void _cursorMoved() {
    final id = _scopeKey.currentState?.list.cursorId;
    if (!mounted || id == null || id == _previewId) return;
    if (!id.startsWith('task-') && _file(id) == null) return;
    if (_unsaved) {
      _leavePreview(id);
      return;
    }
    _setPreview(id);
  }

  void _setPreview(String? id) {
    setState(() {
      _previewId = id;
      _editor = GlobalKey(debugLabel: 'task preview');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _editNext = null;
      _showPreview();
    });
  }

  /// On to the row [id] (null: the preview is closed) once the unsaved text
  /// is saved or dropped; else the cursor goes back to its row.
  Future<void> _leavePreview(String? id) async {
    if (_settling) return;
    _settling = true;
    final settled = await (_editor.currentState?.settled() ?? Future.value(true));
    _settling = false;
    if (!mounted) return;
    final list = _scopeKey.currentState?.list;
    if (!settled) {
      _editNext = null;
      if (_previewId case final back?) list?.select(back);
      return;
    }
    _setPreview(id);
    if (id == null) list?.clearCursor();
  }

  /// E on a task's row: its name in the preview, or on its page where there
  /// is no preview.
  void _editTask(MatterTask t) {
    if (!_twoColumns) {
      _openTask(t, edit: true);
      return;
    }
    final id = 'task-${t.id}';
    if (_previewId == id) {
      _editor.currentState?.edit();
      return;
    }
    _editNext = id;
    _scopeKey.currentState?.list.select(id);
  }

  /// The file or the folder of the matter at [path], in its tree.
  FileEntry? _file(String path) =>
      ownerFileAt(ref, MatterFilesOwner(_id), path);

  /// A click on the row [id]: the cursor, and the preview with it, goes
  /// there; a second one opens it. Enter on a row that has the keyboard's
  /// focus comes here too, and opens.
  void _tap(String id, VoidCallback open) {
    if (!_twoColumns || _clicks.opens(id)) {
      open();
      return;
    }
    // Enter and Space are the row's now, not those of a button left focused.
    WindowKeys.take(context);
    _scopeKey.currentState?.list.select(id);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showPreview());
  }

  /// The right column's top padding and the chat with its margin.
  static const double _columnTop = 8;

  /// The chat's height: the owner's, else what fits the column with the
  /// preview under it, or alone.
  double get _chatHeight {
    final own = ref.read(panelSizesProvider)[_chatSize];
    if (own != null) return own.clamp(_chatLeast, _chatMost);
    if (!_twoColumns) return math.min(420, _chatMost);
    final room = _columnHeight - _columnTop - _gap;
    final double height;
    if (_previewShown) {
      // Beside a preview of the default height: with the one set, the chat
      // would take back what is dragged, and the edge would stand still.
      final least = MediaQuery.textScalerOf(
        context,
      ).scale(280).clamp(280.0, 420.0);
      height = (room - PreviewCard.height - _gap).clamp(least, 900.0);
    } else {
      height = room.clamp(420.0, 900.0);
    }
    return math.min(height, _chatMost);
  }

  static const _chatSize = 'matter.chat';
  static const _previewSize = 'matter.preview';
  static const double _chatLeast = 220;

  /// Its field stays in sight.
  double get _chatMost => math.max(
    _chatLeast,
    _twoColumns
        ? _columnHeight - _columnTop - _gap
        : MediaQuery.sizeOf(context).height * 0.85,
  );

  /// How tall the right column is on the screen.
  double _columnHeight = 0;
  bool _previewShown = false;

  /// What is typed in the history stays as the columns come and go.
  final _historyKey = GlobalKey();
  static const double _gap = 16;

  /// Scrolls the right column when the preview is out of sight. Its place is
  /// known, and a lazy list may not have built it.
  void _showPreview() {
    if (!mounted || !_rightScroll.hasClients) return;
    final p = _rightScroll.position;
    final top = _columnTop + (_hasChat ? _chatHeight + _gap : 0);
    final bottom = top + PreviewCard.heightOf(ref, _previewSize) + _gap;
    var to = p.pixels;
    if (to + p.viewportDimension < bottom) to = bottom - p.viewportDimension;
    if (to > top) to = top;
    to = to.clamp(p.minScrollExtent, p.maxScrollExtent);
    if (to == p.pixels) return;
    p.animateTo(
      to,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
  }

  bool _hasChat = false;

  /// The preview of the chosen task or file; null with none, or when it has
  /// left the page.
  Widget? _preview() {
    final id = _previewId;
    if (id == null) return null;
    void close() => _leavePreview(null);

    if (id.startsWith('task-')) {
      final task = ref
          .watch(matterTasksProvider(_id))
          .valueOrNull
          ?.where((t) => 'task-${t.id}' == id)
          .firstOrNull;
      // One that left the agenda stays while it holds unsaved text.
      if (task == null && !_unsaved) return null;
      final routineId = id.substring('task-'.length);
      return RoutineEditor(
        key: _editor,
        routineId: routineId,
        fromMatterId: _id,
        edit: _editNext == id,
        onStored: () {
          if (mounted) _reload();
        },
        onDirtyChanged: () {
          if (mounted) setState(() {});
        },
        builder: (context, editor) => ShortcutScope(
          onSave: editor.save,
          // Its steps are no rows of the page's list.
          child: KeyListScope.none(
            // Tab goes through it whole, not over to the left column.
            child: FocusTraversalGroup(
            child: PreviewCard(
              id: id,
              name: _previewSize,
              title: editor.nameField(
                context,
                until: task?.routine.name ?? '',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              actions: editor.saveButtons(compact: true),
              notice: editor.problemLine(
                context,
                const EdgeInsets.fromLTRB(16, 4, 16, 4),
              ),
              onOpen: () => _openRoutine(routineId),
              onClose: close,
              child: editor.body(context),
            ),
            ),
          ),
        ),
      );
    }
    final entry = ownerFileAt(ref, MatterFilesOwner(_id), id, watch: true);
    if (entry == null) return null;
    return filePreviewCard(
      context,
      ref,
      name: _previewSize,
      path: id,
      entry: entry,
      onClose: close,
    );
  }

  /// The cursor on the task [routineId]'s row, once it is built.
  void _choose(String routineId) {
    if (mounted) _scopeKey.currentState?.list.select('task-$routineId');
  }

  /// The box shows [conversation], or a new talk when null.
  void _showInBox(Conversation? conversation) => setState(() {
    _boxConversation = conversation;
    _boxStart = null;
    _chatKey = GlobalKey(debugLabel: 'matter chat');
  });

  DateTime _now() => ref.read(mattersClockProvider)();

  void _reload() {
    ref.invalidate(matterDetailProvider(_id));
    ref.invalidate(matterRoutinesProvider(_id));
    ref.invalidate(routineDetailProvider);
    ref.invalidate(mattersProvider);
    ref.invalidate(linkCandidatesProvider);
    // An open row asks again: the conversation may have gone on.
    ref.invalidate(conversationSummaryProvider);
    // The files too: the chat's agent may have written one, and ⌘R must
    // show it (the commitment "Prześledzić odświeżanie widoków").
    ref.invalidate(ownerFolderProvider);
    ref.invalidate(folderListingProvider);
    ref.invalidate(fileContentProvider);
  }

  /// Dziś (and the menu-bar popover) reads itself again: the pin and the
  /// line of state show there, whichever page the matter was opened from.
  void _dayChanged() {
    if (mounted) ref.read(progressChangesProvider.notifier).state++;
  }

  /// Runs a write, reads the matter again, and on failure says what failed
  /// with the server's message. True on success.
  Future<bool> _run(
    String what,
    Future<void> Function(MattersRepository repo) call,
  ) async {
    final repo = ref.read(mattersRepositoryProvider);
    try {
      await call(repo);
      if (mounted) _reload();
      return true;
    } catch (e) {
      if (!mounted) return false;
      showMatterError(context, what, matterErrorText(e));
      _reload();
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(matterDetailProvider(_id));
    // Null while loading or when the matter cannot be read: `value` would
    // rethrow the error here, in build, instead of the body's error box.
    final d = detail.valueOrNull;
    final proposed = d?.matter.status == MatterStatus.proposed;
    // ⌘R reads the matter again; ↑ ↓ Enter walk the mini matters, then the
    // history's conversations (A24's keys, A22 D13); ⌘⇧N opens a mini
    // matter where "Nowa mini sprawa" is offered (A27).
    final canNewMini =
        d != null &&
        !proposed &&
        d.matter.hasTree &&
        d.matter.status != MatterStatus.closed;
    return OpeningWatch(
      kind: OpenedKind.matter,
      id: _id,
      child: ShortcutScope(
      key: _scopeKey,
      onRefresh: _reload,
      // ⌘N adds a task, the page's most frequent new thing (the owner's
      // "skrót klawiszowy do dodawania zadań w widoku sprawy"); ⌘⇧N opens a
      // mini matter where one is offered (A27).
      onNew: d != null && !proposed ? _addTask : null,
      newLabel: 'Dodaj zadanie',
      onNewOther: canNewMini ? () => _newMini(d.matter.title) : null,
      newOtherLabel: 'Nowa mini sprawa',
      onEdit: d != null && !proposed ? () => _edit(d.matter) : null,
      // Tab goes to the chat box first (A28 D7), not to the first row; ↓
      // reaches the rows (A29).
      tabEntersList: false,
      // Tab goes to the chat box's field first, then the rest in reading
      // order (A28 D7; the owner's "przejść tabem do okna czatu").
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Scaffold(
          appBar: AppBar(
            // The tiles stand under it; no tint when a column scrolls.
            scrolledUnderElevation: 0,
            backgroundColor: Theme.of(context).colorScheme.surface,
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    d?.matter.title ?? 'Sprawa',
                    key: const Key('matter-title'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (d != null && !proposed)
                  IconButton(
                    key: const Key('matter-edit-title'),
                    tooltip: 'Zmień tytuł',
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    onPressed: () => _editTitle(d.matter.title),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Odśwież',
                icon: const Icon(Icons.refresh),
                onPressed: _reload,
              ),
              // Pinned on Dziś (personal-agent's ADR-CORE-158): first on the
              // start screen, with its line of state.
              if (d != null && !proposed && d.matter.status != MatterStatus.closed)
                IconButton(
                  key: const Key('matter-pin'),
                  tooltip: d.matter.standing ? 'Odepnij z Dziś' : 'Przypnij na Dziś',
                  isSelected: d.matter.standing,
                  icon: const Icon(Icons.push_pin_outlined),
                  selectedIcon: const Icon(Icons.push_pin),
                  onPressed: () async {
                    if (await _run(
                      d.matter.standing ? 'odpiąć' : 'przypiąć',
                      (r) => r.editMatter(_id, standing: !d.matter.standing),
                    )) {
                      _dayChanged();
                    }
                  },
                ),
              // Its chat's tools and the owner's instructions (ADR-CHAT-159).
              if (d != null && !proposed)
                IconButton(
                  key: const Key('matter-chat-settings'),
                  tooltip: 'Ustawienia rozmowy o sprawie',
                  icon: const Icon(Icons.tune),
                  onPressed: () => showChatSettings(
                    context,
                    chat: MatterChat(_id),
                    title: 'Rozmowa o sprawie: ${d.matter.title}',
                  ),
                ),
              // An older PA has no tree (no move route): not offered (A27).
              if (d != null && !proposed && d.matter.hasTree)
                IconButton(
                  key: const Key('matter-move'),
                  tooltip: 'Przenieś do sprawy…',
                  icon: const Icon(Icons.drive_file_move_outlined),
                  onPressed: () => _move(d.matter),
                ),
              // Closing beside deleting (the owner's "możemy sprawę usunąć
              // ale nie zamknąć"); the state card's menu does it too.
              if (d != null &&
                  !proposed &&
                  d.matter.status != MatterStatus.closed)
                IconButton(
                  key: const Key('matter-close'),
                  tooltip: 'Zamknij sprawę',
                  icon: const Icon(Icons.task_alt),
                  onPressed: _close,
                ),
              if (d != null && d.matter.status == MatterStatus.closed)
                IconButton(
                  key: const Key('matter-reopen'),
                  tooltip: 'Otwórz ponownie',
                  icon: const Icon(Icons.replay),
                  onPressed: () => _run(
                    'otworzyć sprawy ponownie',
                    (r) => r.editMatter(_id, status: MatterStatus.active),
                  ),
                ),
              if (d != null && !proposed)
                IconButton(
                  key: const Key('matter-delete'),
                  tooltip: 'Usuń sprawę',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _delete,
                ),
              const SizedBox(width: 8),
            ],
          ),
          body: detail.when(
            // Read again after a word on a row, the page stays.
            skipLoadingOnReload: true,
            // Nor does it go with unsaved text in the preview when a read
            // fails.
            skipError: _unsaved,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(message: '$e', onRetry: _reload),
            data: _body,
          ),
        ),
      ),
      ),
    );
  }

  /// The chat box about the matter (A28 D7): a talk in the matter's subject,
  /// beside its history; the page reads the matter again after each answer.
  /// Null for a proposed matter, or where the app gave no box (tests).
  Widget? _chat(MatterDetail d) {
    if (d.matter.status == MatterStatus.proposed) return null;
    final panel = ChatPanelHost.panel(
      context,
      ChatPanelSpec(
        subject: UtteranceSubject.matter(_id),
        title: 'Rozmowa o sprawie',
        matterTitle: d.matter.title,
        hint:
            'Napisz, co zrobić w tej sprawie. Agent zna jej zadania, '
            'historię i mini sprawy.',
        onAnswered: () {
          if (mounted) _reload();
        },
        conversation: _boxConversation,
        firstMessage: _boxStart,
        // Once sent, a box built again (a refresh) does not send it again.
        onFirstSent: () => _boxStart = null,
        onNewTalk: () => _showInBox(null),
        text: ref.read(
          panelTextProvider(
            'matter:$_id:${_boxConversation?.conversationId ?? ''}',
          ),
        ),
      ),
      key: _chatKey,
    );
    if (panel == null) return null;
    return panel;
  }

  Widget _body(MatterDetail d) {
    final proposed = d.matter.status == MatterStatus.proposed;
    // The columns and the panels as the owner sets them (Z16).
    ref.watch(panelSizesProvider);
    final hasBox = _chatBoxGiven(d);
    // It keeps what is typed in it when it is scrolled away.
    final history = _KeptAlive(
      key: _historyKey,
      child: _history(d, talkHere: hasBox),
    );
    final left = <Widget>[
      // A mini matter: the matters above it, each a link (A27).
      MatterPathBar(path: d.matter.path, onOpen: _openMatter),
      if (proposed)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ProposedActions(
            idSuffix: d.id,
            onAccept: (s) => _run('przyjąć', (r) => r.accept(_id, s)),
            onDrop: _drop,
          ),
        ),
      if (proposed) _stateCard(d),
      // First (Z16; the owner's "pole co się ruszyło z historią to powinno
      // być wyżej").
      history,
      if (!proposed) ...[
        _agenda(d),
        NeedsPart(
          kind: NeedSubjectKind.matter,
          id: _id,
          live: d.matter.status != MatterStatus.closed,
          wrap: (part) => Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: part,
            ),
          ),
        ),
        LinksPart(
          thing: MentionRef(MentionRef.matter, _id),
          wrap: (part) => Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: SizedBox(width: double.infinity, child: part),
            ),
          ),
        ),
        _miniMatters(d),
        _pins(d),
        // Its folder in matters (F5): notes, uploads, a drop from Finder.
        OwnerFilesCard(
          owner: MatterFilesOwner(_id),
          onTap: _tap,
          titles: {
            for (final l in d.links)
              if (l.kind == MatterLinkKind.routine && l.label.isNotEmpty)
                l.targetId: l.label,
            for (final m in d.miniMatters) m.id: m.title,
          },
        ),
        _stateCard(d),
        _offAgenda(d),
      ],
    ];
    final preview = _preview();
    _previewShown = preview != null;
    final chat = _chat(d);
    _hasChat = chat != null;
    List<Widget> right({required bool previews}) => [
      // Kept while scrolled away, so a talk in progress stays (A34 D2).
      if (chat != null)
        _KeptAlive(
          key: const ValueKey('chat'),
          child: ResizableHeight(
            name: _chatSize,
            // Read here, where the columns are known.
            initial: _chatHeight,
            min: _chatLeast,
            max: _chatMost,
            child: chat,
          ),
        ),
      if (previews && preview != null)
        _KeptAlive(key: const ValueKey('preview'), child: preview),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        _twoColumns = box.maxWidth >= 900;
        if (!_twoColumns) {
          // Built whole: a lazy list would drop the chat below the fold,
          // with what is typed in it, when the window narrows.
          return SingleChildScrollView(
            key: const Key('matter-page-list'),
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!proposed) _tiles(d, columns: 2),
                // A preview with unsaved text stays when the window narrows.
                if (_unsaved && preview != null)
                  _KeptAlive(key: const ValueKey('preview'), child: preview),
                ...left,
                ...right(previews: false),
              ],
            ),
          );
        }
        final columns = LayoutBuilder(
          builder: (context, box) {
            _columnHeight = box.maxHeight;
            const name = 'columns.matter';
            final room = box.maxWidth - ResizeHandle.thickness;
            final share = columnShare(ref, name, initial: 0.5, width: room);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: room * share,
                  // Built whole: ↓ goes only to built rows, and would pass the
                  // files by when the blocks above them fill the window.
                  child: SingleChildScrollView(
                    key: const Key('matter-page-list'),
                    padding: const EdgeInsets.fromLTRB(24, _columnTop, 4, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: left,
                    ),
                  ),
                ),
                ColumnHandle(name: name, share: share, width: room),
                Expanded(
                  child: ListView(
                    controller: _rightScroll,
                    padding: const EdgeInsets.fromLTRB(4, _columnTop, 24, 8),
                    children: right(previews: true),
                  ),
                ),
              ],
            );
          },
        );
        if (proposed) return columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: _tiles(d, columns: 4),
            ),
            Expanded(child: columns),
          ],
        );
      },
    );
  }

  bool _chatBoxGiven(MatterDetail d) =>
      d.matter.status != MatterStatus.proposed && ChatPanelHost.given(context);

  // ── The tiles (Z13) ──────────────────────────────────────────────────────

  /// What the matter waits for, its next step, what is late and what moved,
  /// seen from afar over the columns.
  Widget _tiles(MatterDetail d, {required int columns}) {
    final m = d.matter;
    final p = m.progress;
    final moved = m.moved;
    final waits = m.waitingFor.isNotEmpty;
    final tiles = <Widget>[
      _factTile(
        'waiting-for',
        'Czeka na',
        m.waitingFor,
        Icons.hourglass_empty,
        (r, v) => r.editMatter(_id, waitingFor: v),
        tone: waits ? SignalTone.waiting : SignalTone.none,
      ),
      _factTile(
        'next-step',
        'Następny krok',
        m.nextStep,
        Icons.arrow_forward,
        (r, v) => r.editMatter(_id, nextStep: v),
      ),
      SignalTile(
        key: const Key('matter-tile-late'),
        icon: Icons.warning_amber,
        label: 'Zaległe',
        value: p.overdue == 0 ? 'nic' : _tasks(p.overdue),
        tone: p.overdue == 0 ? SignalTone.none : lateTone(p.late),
      ),
      SignalTile(
        key: const Key('matter-tile-moved'),
        icon: Icons.trending_up,
        label: 'Ruszone',
        value: moved == null ? 'nie w tym tygodniu' : _movedWords(moved.line),
        tone: moved == null ? SignalTone.none : SignalTone.moved,
      ),
    ];
    Widget row(List<Widget> some) => SizedBox(
      // Two lines of text and the edges.
      height: 20 + MediaQuery.textScalerOf(context).scale(44),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, t) in some.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: t),
          ],
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: columns == 4
          ? row(tiles)
          : Column(
              children: [
                row(tiles.sublist(0, 2)),
                const SizedBox(height: 12),
                row(tiles.sublist(2)),
                const SizedBox(height: 8),
              ],
            ),
    );
  }

  static String _tasks(int n) {
    if (n == 1) return '1 zadanie';
    final few = n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14);
    return '$n ${few ? 'zadania' : 'zadań'}';
  }

  /// PA's "ruszone wczoraj: …" under the tile's own "Ruszone".
  static String _movedWords(String line) =>
      line.startsWith('ruszone ') ? line.substring('ruszone '.length) : line;

  /// A tile the owner may write in, by a click or its pencil.
  Widget _factTile(
    String key,
    String title,
    String value,
    IconData icon,
    Future<void> Function(MattersRepository r, String v) save, {
    SignalTone tone = SignalTone.none,
  }) {
    void edit() => _editField(title, value, save, PaLimits.matterText);
    return SignalTile(
      key: Key('matter-field-$key'),
      icon: icon,
      label: title,
      value: value.isEmpty ? '—' : value,
      tone: tone,
      onTap: edit,
      action: IconButton(
        key: Key('matter-edit-$key'),
        icon: const Icon(Icons.edit_outlined, size: 18),
        tooltip: 'Zmień',
        visualDensity: VisualDensity.compact,
        onPressed: edit,
      ),
    );
  }

  Future<void> _editField(
    String title,
    String value,
    Future<void> Function(MattersRepository r, String v) save,
    int? maxLength,
  ) async {
    final text = await askMatterText(
      context,
      title: title,
      initial: value,
      maxLength: maxLength,
    );
    if (text == null || text == value) return;
    await _run('zapisać', (r) => save(r, text));
  }

  // ── The state ────────────────────────────────────────────────────────────

  Widget _stateCard(MatterDetail d) {
    final m = d.matter;
    final proposed = m.status == MatterStatus.proposed;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        children: [
          ListTile(
            title: Text(statusLine(m, _now()), key: const Key('matter-status')),
            subtitle: !proposed || m.moved == null
                ? null
                : MovedLine(m.moved!),
            trailing: proposed
                ? null
                : PopupMenuButton<MatterStatus>(
                    key: const Key('matter-status-menu'),
                    icon: const Icon(Icons.swap_horiz),
                    tooltip: 'Zmień status',
                    onSelected: (s) => _run(
                      'zmienić statusu',
                      (r) => r.editMatter(_id, status: s),
                    ),
                    itemBuilder: (_) => [
                      for (final s in const [
                        MatterStatus.active,
                        MatterStatus.waiting,
                        MatterStatus.paused,
                        MatterStatus.closed,
                      ])
                        PopupMenuItem(
                          key: Key('matter-status-${s.name}'),
                          value: s,
                          enabled: s != m.status,
                          child: Text(s.label),
                        ),
                    ],
                  ),
          ),
          // The whole tree's progress (Z9 D1), under the status.
          if (!proposed && m.hasTree && !m.progress.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: MatterProgressView(matter: m),
              ),
            ),
          if (!proposed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: NatureSection(
                  subject: NatureSubject.matter,
                  id: _id,
                  nature: m.nature,
                ),
              ),
            ),
          // A pinned matter's line on Dziś; its agent keeps it, the owner
          // may correct it.
          if (m.standing)
            _field(
              'state-line',
              'Linijka stanu na Dziś',
              m.stateLine,
              (r, v) async {
                await r.editMatter(_id, stateLine: v);
                _dayChanged();
              },
              // PA's limit of the line (ADR-CORE-158).
              maxLength: 120,
            ),
          // Of the others the tiles tell these two.
          if (proposed) ...[
            _field(
              'next-step',
              'Następny krok',
              m.nextStep,
              (r, v) => r.editMatter(_id, nextStep: v),
              maxLength: PaLimits.matterText,
            ),
            _field(
              'waiting-for',
              'Czeka na',
              m.waitingFor,
              (r, v) => r.editMatter(_id, waitingFor: v),
              maxLength: PaLimits.matterText,
            ),
          ],
          _field(
            'keywords',
            'Słowa kluczowe',
            m.keywords,
            (r, v) => r.editMatter(_id, keywords: v),
            maxLength: PaLimits.matterKeywords,
          ),
        ],
      ),
    );
  }

  Widget _field(
    String key,
    String title,
    String value,
    Future<void> Function(MattersRepository r, String v) save, {
    int? maxLength,
  }) {
    return ListTile(
      key: Key('matter-field-$key'),
      dense: true,
      title: Text(title),
      subtitle: Text(value.isEmpty ? '—' : value),
      trailing: IconButton(
        key: Key('matter-edit-$key'),
        icon: const Icon(Icons.edit_outlined),
        tooltip: 'Zmień',
        onPressed: () => _editField(title, value, save, maxLength),
      ),
    );
  }

  Future<void> _editTitle(String title) async {
    final text = await askMatterText(
      context,
      title: 'Tytuł',
      initial: title,
      maxLength: PaLimits.matterTitle,
    );
    if (text == null || text.isEmpty || text == title) return;
    await _run('zmienić tytułu', (r) => r.editMatter(_id, title: text));
  }

  /// The matter's fields in one window (E, Z7 D1): this one's, or a mini
  /// matter's under the cursor.
  Future<void> _edit(MatterSummary m) async {
    final repo = ref.read(mattersRepositoryProvider);
    final saved = await editMatterFields(
      context,
      m,
      (e) => repo.editMatter(
        m.id,
        title: e.title,
        nextStep: e.nextStep,
        waitingFor: e.waitingFor,
        keywords: e.keywords,
      ),
    );
    if (saved && mounted) _reload();
  }

  // ── The mini matters (A27) ───────────────────────────────────────────────

  /// Opens another matter of the tree (a mini matter, or one above) over this
  /// page; this one is read again on return.
  Future<void> _openMatter(String id) async {
    await pushDeskPage<void>(
      context,
      MatterPageRequest(id),
      (_) => MatterPage(matterId: id),
    );
    if (mounted) _reload();
  }

  /// Its threads, one level down (theirs counted), and "Nowa mini sprawa"
  /// while the matter is open (PA opens nothing under a closed one). Only
  /// with a mini matter there (Z9 D1, the owner's "nie wiem po co jest"): the
  /// first one is made by ⌘⇧N.
  Widget _miniMatters(MatterDetail d) {
    final m = d.matter;
    final closed = m.status == MatterStatus.closed;
    // An older PA has no tree: it would open a "mini" matter at the top.
    if (!m.hasTree || d.miniMatters.isEmpty) return const SizedBox.shrink();
    return MatterPageCard(
      key: const Key('matter-mini-block'),
      title: 'Mini sprawy',
      actions: [
        if (!closed)
          TextButton.icon(
            key: const Key('matter-new-mini'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Nowa mini sprawa'),
            onPressed: () => _newMini(m.title),
          ),
      ],
      children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: MiniMatterRows(
              nodes: [for (final c in d.miniMatters) MatterTreeNode(c)],
              onOpen: _openMatter,
              onEdit: _edit,
              firstKeyIndex: _taskKeyRows,
            ),
          ),
      ],
    );
  }

  /// How many rows of the key list the tasks take, before the mini matters.
  int get _taskKeyRows =>
      ref.watch(matterTasksProvider(_id)).valueOrNull?.length ?? 0;

  /// "Przenieś do sprawy…": under another matter, or to the top.
  Future<void> _move(MatterSummary m) async {
    final target = await pickMoveTarget(context, matter: m);
    if (target == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await _run(
      'przenieść sprawy',
      (r) => r.moveMatter(_id, parentId: target.parentId),
    );
    if (ok) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Przeniesiono: ${target.label}')),
        );
    }
  }

  Future<void> _newMini(String parentTitle) async {
    final form = await askNewMatter(context, parentTitle: parentTitle);
    if (form == null || !mounted) return;
    await _run(
      'otworzyć mini sprawy',
      (r) => r.createMatter(
        title: form.title,
        keywords: form.keywords,
        nextStep: form.nextStep,
        parentId: _id,
      ),
    );
  }

  // ── The agenda ───────────────────────────────────────────────────────────

  Widget _agenda(MatterDetail d) {
    final tasks = ref.watch(matterTasksProvider(_id));
    final all = tasks.valueOrNull ?? const <MatterTask>[];
    final current = [for (final t in all) if (!t.late.isLate) t];
    final late = [for (final t in all) if (t.late.isLate) t];
    final ordered = [...current, ...late];
    final routineLinks = {
      for (final l in d.links)
        if (l.kind == MatterLinkKind.routine) l.targetId: l,
    };
    return _Block(
      title: 'Zadania',
      count: _countOf(d.matter.progress),
      actions: [
        TextButton.icon(
          key: const Key('matter-add-task'),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Dodaj zadanie'),
          onPressed: _addTask,
        ),
        TextButton.icon(
          key: const Key('matter-link'),
          icon: const Icon(Icons.link, size: 18),
          label: const Text('Dołącz…'),
          onPressed: () => _link(d),
        ),
      ],
      children: tasks.when(
        // Read again after a word on a row, the page stays.
        skipLoadingOnReload: true,
        loading: () => [const LinearProgressIndicator()],
        error: (e, _) => [
          ListTile(
            key: const Key('matter-tasks-error'),
            dense: true,
            title: const Text('Nie udało się wczytać zadań'),
            trailing: TextButton(
              onPressed: () => ref.invalidate(matterRoutinesProvider(_id)),
              child: const Text('Ponów'),
            ),
          ),
        ],
        data: (list) => list.isEmpty
            ? [
                const ListTile(
                  key: Key('matter-tasks-empty'),
                  dense: true,
                  title: Text('Brak zadań. Dodaj albo dołącz istniejące.'),
                ),
              ]
            : [
                // Rows of the key list after the mini matters (A29): ↓
                // reaches them, Space ticks, Enter opens the task's page,
                // Tab goes round its buttons.
                // The late ones under the current (Z13).
                for (final (i, t) in ordered.indexed) ...[
                  if (i == current.length)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: LateHeading(
                        late.length,
                        late: gravest(late.map((t) => t.late)),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: KeyRow(
                      index: i,
                      id: 'task-${t.id}',
                      onOpen: () => _openTask(t),
                      onEdit: () => _editTask(t),
                      onDone: t.canTick ? () => _done(t) : null,
                      child: _taskRow(
                        t,
                        routineLinks[t.id],
                        matterTitle: d.matter.title,
                      ),
                    ),
                  ),
                ],
              ],
      ),
    );
  }

  /// "2 z 5" of the whole tree; nothing where nothing is counted.
  static String _countOf(MatterProgress p) {
    final total = p.done + p.open;
    return total == 0 ? '' : '${p.done} z $total';
  }

  /// The task's own page beside the rail, by Enter or a click (A34 D3);
  /// back here, the task stays chosen.
  void _openTask(MatterTask t, {bool edit = false}) =>
      _openRoutine(t.routine.id, edit: edit);

  Future<void> _openRoutine(
    String routineId, {
    bool edit = false,
    String? endedRow,
  }) async {
    // Not two editors of one task with different text.
    // Waits only when there is something to ask: ⌘ with a click is heard
    // only by a page opened at once.
    if (_unsaved && !await _settledFor(routineId)) return;
    requestPage(
      ref,
      RoutinePageRequest(
        routineId,
        fromMatterId: _id,
        edit: edit,
        onClosed: () {
          if (!mounted) return;
          _reload();
          if (endedRow == null) return _choose(routineId);
          unawaited(_chooseEnded(routineId, endedRow));
        },
      ),
    );
  }

  /// Back from an ended task: on its row, or on the agenda's if it was taken
  /// back there.
  Future<void> _chooseEnded(String routineId, String row) async {
    List<MatterTask> tasks;
    try {
      tasks = await ref.read(matterTasksProvider(_id).future);
    } on Object {
      tasks = const [];
    }
    if (tasks.any((t) => t.routine.id == routineId)) return _choose(routineId);
    if (mounted) _scopeKey.currentState?.list.select(row);
  }

  Widget _taskRow(MatterTask t, MatterLink? link, {String matterTitle = ''}) {
    return SignalRow(
      key: Key('matter-task-${t.id}'),
      title: t.routine.name,
      kind: t.routine.nature?.kind ?? '',
      when: t.when,
      late: t.late,
      steps: t.routine.steps.isEmpty
          ? null
          : (
              done: t.routine.steps.where((s) => s.done).length,
              total: t.routine.steps.length,
            ),
      onTap: () => _tap('task-${t.id}', () => _openTask(t)),
      subtitle: CommitmentSubtitle.maybe(
        moved: t.routine.moved,
        mark: t.routine.nature == null
            ? null
            : NatureMark(
                subject: NatureSubject.commitment,
                id: t.id,
                nature: t.routine.nature,
              ),
      ),
      actions: [
          if (t.canTick)
            IconButton(
              key: Key('matter-task-done-${t.id}'),
              tooltip: 'Zrobione',
              icon: const Icon(Icons.check),
              onPressed: () => _done(t),
            ),
          if (t.canTick && !t.routine.isTriage)
            NotDoneButton(
              key: Key('matter-task-skip-${t.id}'),
              routineId: t.id,
              name: t.routine.name,
              kind: t.routine.kind,
              scheduledFor: t.scheduledFor ?? t.routine.dueOn,
              before: () => _settledFor(t.id),
              onStored: () {
                if (mounted) _reload();
              },
            ),
          // A27: a task becomes a mini matter in a talk of this matter.
          if (!t.routine.isRecurring)
            IconButton(
              key: Key('matter-task-split-${t.id}'),
              tooltip: 'Zamień w mini sprawę…',
              icon: const Icon(Icons.call_split),
              onPressed: () => _split(t, matterTitle),
            ),
          if (link != null)
            IconButton(
              key: Key('matter-task-unlink-${t.id}'),
              tooltip: 'Odłącz od sprawy',
              icon: const Icon(Icons.link_off),
              onPressed: () => _unlink(link),
            ),
          IconButton(
            key: Key('matter-task-archive-${t.id}'),
            tooltip: 'Usuń z agendy',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _archive(t),
          ),
      ],
    );
  }

  /// "Zamień w mini sprawę…" (A27): a new talk in this matter, beside the
  /// rail, with "Rozbij zadanie „…” na kroki: " in its field. The matter's
  /// agent splits the task when the owner sends it (A26's `split_task`): the
  /// task turns into a mini matter of its name with its steps, as the owner
  /// asked ("zamienia się w mini sprawę"). PA has no route for a split, and
  /// the agent picks the first steps when the owner names none. The page is
  /// read again after Back.
  void _split(MatterTask t, String matterTitle) {
    requestPage(
      ref,
      TalkPageRequest(
        text: splitLine(t.routine.name),
        matterId: _id,
        matterTitle: matterTitle,
        onClosed: () {
          if (mounted) _reload();
        },
      ),
    );
  }

  Future<void> _addTask() async {
    final task = await askMatterTask(context, _now());
    if (task == null || !mounted) return;
    await _run(
      'dodać zadania',
      (r) => r.addTask(_id, task.name, dueOn: task.dueOn),
    );
  }

  /// Unsaved text of the task [routineId] in the preview is settled first;
  /// false when the owner goes back to it.
  Future<bool> _settledFor(String routineId) async {
    if (!_unsaved || _previewId != 'task-$routineId') return true;
    return await _editor.currentState!.settled() && mounted;
  }

  Future<void> _done(MatterTask t) async {
    if (!await _settledFor(t.id) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(mattersRepositoryProvider);
    final ok = await _run(
      'odhaczyć zadania',
      (r) => r.resolveTask(t.id, scheduledFor: t.scheduledFor),
    );
    if (!ok) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('matter-task-snackbar'),
          content: Text('Zrobione: ${t.routine.name}'),
          persist: false,
          action: SnackBarAction(
            key: const Key('matter-task-undo'),
            label: 'Cofnij',
            // The page may be gone by then: the undo still goes out.
            onPressed: () => mounted
                ? _run(
                    'cofnąć',
                    (r) => r.unresolveTask(t.id, scheduledFor: t.scheduledFor),
                  )
                : repo.unresolveTask(t.id, scheduledFor: t.scheduledFor),
          ),
        ),
      );
  }

  /// Off the agenda: archived, which personal-agent never takes back, so it
  /// is asked first (A11 D1).
  Future<void> _archive(MatterTask t) async {
    if (!await _settledFor(t.id) || !mounted) return;
    final yes = await confirmMatterAction(
      context,
      key: const Key('matter-task-archive-dialog'),
      title: 'Usunąć z agendy?',
      content:
          '„${t.routine.name}” trafi do archiwum rutyn i nie wróci. '
          'Żeby tylko odpiąć je od sprawy, wybierz „Odłącz”.',
      action: 'Usuń',
    );
    if (yes != true || !mounted) return;
    await _run('usunąć zadania', (r) => r.archiveTask(t.id));
  }

  // ── What is joined ──────────────────────────────────────────────────────

  Widget _pins(MatterDetail d) => _joined('Przypięte', [
    for (final l in d.links)
      if (l.kind == MatterLinkKind.pin) l,
  ]);

  /// The tasks and routines of the matter that are not on its agenda (done,
  /// paused, ended or archived: a link carries no status, so one label says
  /// it), last in the column (Z7 D4; the owner's "trzeba zmienić nazwę i
  /// przenieść tą sekcję na dół tej kolumny").
  Widget _offAgenda(MatterDetail d) {
    final tasks = ref.watch(matterTasksProvider(_id));
    // While the tasks are being read the block keeps what it had: a task just
    // added has its link already and must not flash here as put away.
    if (tasks.hasValue && !tasks.isLoading) {
      final onAgenda = {for (final t in tasks.requireValue) t.id};
      _putAway = {
        for (final l in d.links)
          if (l.kind == MatterLinkKind.routine &&
              !onAgenda.contains(l.targetId))
            l.id,
      };
    }
    final known = {
      for (final r
          in ref.watch(matterRoutinesProvider(_id)).valueOrNull ??
              const <Routine>[])
        r.id: r,
    };
    final rows = [
      for (final l in d.links)
        if (_putAway.contains(l.id)) l,
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    // In the key list after the files, before the history.
    const first = 2 * OwnerFilesCard.firstKeyIndex - 500;
    return _Block(
      title: 'Zakończone i odłożone',
      children: [
        for (final (i, l) in rows.indexed)
          if (l.missing)
            _joinedRow(l)
          else
            KeyRow(
              index: first + i,
              id: 'ended-${l.id}',
              onOpen: () => _openRoutine(l.targetId, endedRow: 'ended-${l.id}'),
              // Space takes a done one back, as it ticks an open one.
              onDone: known[l.targetId]?.resolved == null
                  ? null
                  : () => _takeBack(known[l.targetId]!),
              child: _joinedRow(l, routine: known[l.targetId]),
            ),
      ],
    );
  }

  /// A done (or let go) task is open again (Z15; the owner's "cofnięcie
  /// wykonania zadania w sprawie powinno być możliwe"). personal-agent opens
  /// a matter its last task had closed.
  Future<void> _takeBack(Routine r) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await _run('cofnąć zadania', (repo) => repo.unresolveTask(r.id))) {
      return;
    }
    _dayChanged();
    // The message of the tick may still offer the same undo.
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Znów do zrobienia: ${r.name}')));
  }

  /// The links of [_offAgenda] when the tasks were last known.
  Set<String> _putAway = const {};

  /// A block of links, each with Odłącz; none, no block.
  Widget _joined(String title, List<MatterLink> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return _Block(
      title: title,
      children: [
        for (final l in rows) _joinedRow(l),
      ],
    );
  }

  /// One link with Odłącz. A task opens on its page by a click; a done one
  /// has a tick that takes it back.
  Widget _joinedRow(MatterLink l, {Routine? routine}) {
    final tick = routine?.resolved;
    final done = tick?.status == OccurrenceStatus.done;
    return ListTile(
      key: Key('matter-joined-${l.id}'),
      dense: true,
      enabled: !l.missing,
      onTap: l.kind == MatterLinkKind.routine && !l.missing
          ? () => _openRoutine(l.targetId, endedRow: 'ended-${l.id}')
          : null,
      leading: tick == null
          ? Icon(
              l.kind == MatterLinkKind.pin
                  ? Icons.push_pin_outlined
                  : Icons.event_repeat_outlined,
            )
          : IconButton(
              key: Key('matter-ended-undo-${l.targetId}'),
              tooltip: done
                  ? 'Zrobione. Cofnij (Spacja)'
                  : 'Odpuszczone. Cofnij (Spacja)',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              icon: Icon(
                done ? Icons.check_circle : Icons.remove_circle_outline,
                color: done
                    ? toneColors(context, SignalTone.moved)?.ink
                    : null,
              ),
              onPressed: () => _takeBack(routine!),
            ),
      title: Text(l.label.isEmpty ? l.targetId : l.label),
      subtitle: l.missing
          ? const Text('już nie istnieje')
          : tick != null
          ? Text('${done ? 'zrobione' : 'odpuszczone'} ${tick.scheduledFor}')
          : l.kind == MatterLinkKind.routine
          ? Text(
              routine != null
                  ? 'zakończone'
                  : 'poza agendą: wstrzymane, zakończone albo w archiwum',
            )
          : null,
      trailing: IconButton(
        key: Key('matter-link-remove-${l.id}'),
        icon: const Icon(Icons.link_off),
        tooltip: 'Odłącz',
        onPressed: () => _unlink(l),
      ),
    );
  }

  Future<void> _link(MatterDetail d) async {
    final picked = await pickLinkTarget(
      context,
      matterId: _id,
      joined: {for (final l in d.links) l.targetId},
    );
    if (picked == null || !mounted) return;
    await _run('dołączyć', (r) => r.link(_id, picked.kind, picked.targetId));
  }

  Future<void> _unlink(MatterLink l) async {
    final yes = await confirmMatterAction(
      context,
      key: const Key('matter-unlink-dialog'),
      title: 'Odłączyć od sprawy?',
      content:
          '„${l.label.isEmpty ? l.targetId : l.label}” przestanie '
          'należeć do tej sprawy; samo zostaje.',
      action: 'Odłącz',
    );
    if (yes != true || !mounted) return;
    await _run('odłączyć', (r) => r.unlink(_id, l.id));
  }

  // ── The history ──────────────────────────────────────────────────────────

  Widget _history(MatterDetail d, {bool talkHere = false}) {
    final story = _story(d);
    // The conversations' places in the key list, top to bottom, after the
    // left column's: the mini matters (A27), the tasks (A29), the files.
    // So ↓ enters the page at the tasks, though the history stands over them.
    const first = 2 * OwnerFilesCard.firstKeyIndex;
    final shown = _storyShown(story);
    final index = <_StoryLine, int>{};
    for (final s in story) {
      if (s.conversation != null) index[s] = first + index.length;
    }
    return _Block(
      title: 'Historia',
      actions: [
        TextButton.icon(
          key: const Key('matter-add-entry'),
          icon: const Icon(Icons.note_add_outlined, size: 18),
          label: const Text('Dodaj wpis'),
          onPressed: _addEntry,
        ),
      ],
      children: [
        // What moved is a note of the history; a matter only proposed takes
        // none.
        if (d.matter.status != MatterStatus.proposed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: ProgressField(
              lines: 2,
              maxLength: PaLimits.matterEntry,
              onSay: (text) async {
                final kept = await sayOnMatter(context, ref, _id, text);
                // What was just written is in sight.
                if (kept && mounted && _storyKind != null) {
                  setState(() => _storyKind = _StoryKind.notes);
                }
                return kept;
              },
            ),
          ),
        if (story.isEmpty)
          const ListTile(
            dense: true,
            title: Text('Nic się jeszcze nie wydarzyło.'),
          ),
        if (story.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in _StoryKind.values)
                  ChoiceChip(
                    key: Key('matter-story-filter-${k.name}'),
                    label: Text('${k.label} ${story.where(k.takes).length}'),
                    selected: k == shown,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _storyKind = k),
                  ),
              ],
            ),
          ),
          ResizableHeight(
            name: 'matter.history',
            initial: 220,
            min: 96,
            child: SingleChildScrollView(
              key: ValueKey('matter-story-${shown.name}'),
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!story.any(shown.takes))
                    const ListTile(dense: true, title: Text('Nic takiego.')),
                  for (final (i, s) in story.indexed)
                    if (shown.takes(s))
                      _storyRow(
                        s,
                        position: i,
                        conversationIndex: index[s],
                        talkHere: talkHere,
                      ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// The kind of the history's lines the owner picked; null for the first
  /// that has any (the owner's "domyślnie … wpisów użytkownika, jeśli pusty to
  /// chaty, jeśli puste to akcje systemowe").
  _StoryKind? _storyKind;

  _StoryKind _storyShown(List<_StoryLine> story) =>
      _storyKind ??
      _StoryKind.values.firstWhere(
        (k) => story.any(k.takes),
        orElse: () => _StoryKind.notes,
      );

  List<_StoryLine> _story(MatterDetail d) {
    final lines = <_StoryLine>[
      for (final e in d.timeline)
        if (!isConversationBookkeeping(e))
          _StoryLine(at: e.createdAt, day: e.day, text: storyText(e), entry: e),
      // Its own conversations, then those of the matters below it
      // (personal-agent's ADR-CORE-141), which name their matter.
      for (final (mini, list) in [
        (false, d.links),
        (true, d.miniConversations),
      ])
        for (final l in list)
          if (l.kind == MatterLinkKind.conversation && !l.missing)
            _StoryLine(
              at: l.lastAt ?? l.createdAt,
              day: l.day ?? '',
              text:
                  '${!mini
                      ? 'Rozmowa'
                      : l.matterTitle == null
                      ? 'Rozmowa w mini sprawie'
                      : 'Rozmowa w „${l.matterTitle}”'}'
                  ': ${l.label.isEmpty ? '…' : l.label}'
                  '${l.turns > 0 ? ' (${l.turns})' : ''}',
              conversation: l,
              mini: mini,
            ),
    ];
    lines.sort((a, b) {
      final ta = a.at, tb = b.at;
      if (ta == null || tb == null) return tb == null ? -1 : 1;
      return tb.compareTo(ta);
    });
    return lines;
  }

  /// [position] keys a line with no id of its own (a tick): two ticks of a
  /// routine read the same, so their text cannot key them (D15).
  Widget _storyRow(
    _StoryLine s, {
    required int position,
    int? conversationIndex,
    bool talkHere = false,
  }) {
    final c = s.conversation;
    if (c != null) {
      return _conversationRow(
        s,
        c,
        conversationIndex ?? 0,
        talkHere: talkHere,
      );
    }
    final e = s.entry;
    return ListTile(
      key: Key('matter-story-${e?.id ?? 'line-$position'}'),
      dense: true,
      leading: _day(s),
      title: MentionText(
        s.text,
        source: MentionRef(MentionRef.matter, _id),
      ),
      trailing: e != null && e.removable && e.kind == MatterEntryKind.note
          ? IconButton(
              key: Key('matter-entry-delete-${e.id}'),
              icon: const Icon(Icons.close),
              tooltip: 'Usuń wpis',
              onPressed: () => _removeEntry(e),
            )
          : null,
    );
  }

  Widget _day(_StoryLine s) => SizedBox(
    width: 72,
    child: Text(
      relativeDay(s.at, s.day, _now()),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );

  /// A conversation of the history (A22): a click opens it into the summary
  /// of its joined span, and a second one closes it.
  Widget _conversationRow(
    _StoryLine s,
    MatterLink c,
    int index, {
    bool talkHere = false,
  }) {
    final open = _open.contains(c.id);
    // One lookup of the conversation at a time, its own button spinning.
    final busy =
        _finding.contains('open:${c.id}') || _finding.contains('here:${c.id}');
    void toggle() =>
        setState(() => open ? _open.remove(c.id) : _open.add(c.id));
    return Column(
      key: Key(
        // By the link: one conversation may be joined in several parts.
        s.mini
            ? 'matter-story-mini-conversation-${c.id}'
            : 'matter-story-conversation-${c.id}',
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyRow(
          index: index,
          id: 'conversation-${c.id}',
          onOpen: toggle,
          child: ListTile(
            key: Key('matter-story-row-${c.id}'),
            dense: true,
            leading: _day(s),
            title: Text(s.text),
            onTap: toggle,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: Key('matter-story-expand-${c.id}'),
                  icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                  tooltip: open ? 'Zwiń' : 'Pokaż podsumowanie',
                  onPressed: toggle,
                ),
                // A conversation of a matter below is unlinked on that
                // matter's page.
                if (!s.mini)
                  IconButton(
                    key: Key('matter-link-remove-${c.id}'),
                    icon: const Icon(Icons.link_off),
                    tooltip: 'Odłącz rozmowę',
                    onPressed: () => _unlink(c),
                  ),
              ],
            ),
          ),
        ),
        if (open)
          ConversationSummaryView(
            link: c,
            actions: [
              TextButton.icon(
                key: Key('matter-story-open-${c.id}'),
                icon: _spinnerOr(
                  _finding.contains('open:${c.id}'),
                  Icons.forum_outlined,
                ),
                label: const Text('Przejdź do wątku'),
                onPressed: busy ? null : () => _openThread(c),
              ),
              // The talk in this page's own box, to go on with it here
              // (A34 D2, the owner's "historyczne chaty powinny się tam
              // właśnie wyświetlać"); only where the page has a box.
              if (talkHere)
                TextButton.icon(
                  key: Key('matter-story-here-${c.id}'),
                  icon: _spinnerOr(
                    _finding.contains('here:${c.id}'),
                    Icons.chat_outlined,
                  ),
                  label: const Text('Rozmawiaj tutaj'),
                  onPressed: busy ? null : () => _talkHere(c),
                ),
            ],
          ),
      ],
    );
  }

  /// Opens the whole thread of [c] beside the rail, over this page (A23's
  /// page request, A19's ConversationPageRequest); Back returns here and the
  /// matter is read again, since the talk may have gone on. A link carries
  /// no session, which a thread needs to go on, so the conversation is found
  /// in PA's list first.
  Future<void> _openThread(MatterLink c) => _findThen(
    c,
    'open',
    (conversation) => requestPage(
      ref,
      ConversationPageRequest(
        conversation,
        onClosed: () {
          if (mounted) _reload();
        },
      ),
    ),
  );

  /// The talk of [c] in the page's box, to go on with it here (A34 D2).
  Future<void> _talkHere(MatterLink c) => _findThen(c, 'here', _showInBox);

  /// Finds the conversation of [c] in PA's list, which a thread needs to go
  /// on (a link carries no session), then [then] it; [what] names the
  /// button that spins meanwhile.
  Future<void> _findThen(
    MatterLink c,
    String what,
    void Function(Conversation conversation) then,
  ) async {
    final tag = '$what:${c.id}';
    setState(() => _finding.add(tag));
    try {
      final all = await ref.read(chatRepositoryProvider).listConversations();
      if (!mounted) return;
      final conversation = all
          .where((x) => x.conversationId == c.targetId)
          .firstOrNull;
      if (conversation == null) {
        showMatterError(context, 'otworzyć wątku', 'tej rozmowy już nie ma');
        return;
      }
      then(conversation);
    } catch (e) {
      if (mounted) showMatterError(context, 'otworzyć wątku', '$e');
    } finally {
      if (mounted) setState(() => _finding.remove(tag));
    }
  }

  static Widget _spinnerOr(bool spinning, IconData icon) => spinning
      ? const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      : Icon(icon, size: 18);

  Future<void> _addEntry() async {
    final text = await askMatterText(
      context,
      title: 'Dodaj wpis',
      multiline: true,
      maxLength: PaLimits.matterEntry,
      // A report (a workout, a lesson) is one entry, kept whole (ADR-CORE-158).
      hint: 'Co się wydarzyło: jedno zdanie albo cała relacja',
    );
    if (text == null || text.isEmpty || !mounted) return;
    await _run('dodać wpisu', (r) => r.addEntry(_id, text));
  }

  Future<void> _removeEntry(MatterEntry e) async {
    final yes = await confirmMatterAction(
      context,
      key: const Key('matter-entry-delete-dialog'),
      title: 'Usunąć wpis?',
      content: '„${e.text}”',
      action: 'Usuń',
    );
    if (yes != true || !mounted) return;
    await _run('usunąć wpisu', (r) => r.deleteEntry(_id, e.id!));
  }

  // ── The matter itself ────────────────────────────────────────────────────

  Future<void> _delete() async {
    final yes = await confirmMatterAction(
      context,
      key: const Key('matter-delete-dialog'),
      title: 'Usunąć sprawę?',
      content:
          'Sprawa zniknie z jej historią i powiązaniami; rozmowy, '
          'rutyny i pinezki zostaną.',
      action: 'Usuń',
    );
    if (yes != true || !mounted) return;
    final navigator = Navigator.of(context);
    if (await _run('usunąć sprawy', (r) => r.deleteMatter(_id))) {
      navigator.pop();
    }
  }

  /// Closes the matter, its mini matters with it; personal-agent holds its
  /// open tasks and gives them back when it is opened again.
  Future<void> _close() async {
    final yes = await confirmMatterAction(
      context,
      key: const Key('matter-close-dialog'),
      title: 'Zamknąć sprawę?',
      content:
          'Zamknie się z mini sprawami; otwarte zadania poczekają. '
          '„Otwórz ponownie” przywróci jedno i drugie.',
      action: 'Zamknij',
    );
    if (yes != true || !mounted) return;
    await _run(
      'zamknąć sprawy',
      (r) => r.editMatter(_id, status: MatterStatus.closed),
    );
  }

  Future<void> _drop() async {
    if (await confirmDrop(context) != true || !mounted) return;
    final navigator = Navigator.of(context);
    if (await _run('odrzucić', (r) => r.drop(_id))) navigator.pop();
  }
}

/// What the history shows (Z16).
enum _StoryKind {
  notes('Notatki'),
  talks('Rozmowy'),
  actions('Akcje'),
  all('Wszystko');

  const _StoryKind(this.label);
  final String label;

  bool takes(_StoryLine s) {
    final note = switch (s.entry) {
      MatterEntry(kind: MatterEntryKind.note) => true,
      // personal-agent's own line of a file written is no one's words.
      MatterEntry(kind: MatterEntryKind.progress, :final source) =>
        source != 'file',
      _ => false,
    };
    return switch (this) {
      notes => note,
      talks => s.conversation != null,
      actions => s.conversation == null && !note,
      all => true,
    };
  }
}

/// One line of the history: an entry or a conversation, at its time.
class _StoryLine {
  const _StoryLine({
    required this.at,
    required this.day,
    required this.text,
    this.entry,
    this.conversation,
    this.mini = false,
  });
  final DateTime? at;
  final String day;
  final String text;
  final MatterEntry? entry;
  final MatterLink? conversation;

  /// A conversation of a matter below (`mini_matter_conversations`): named
  /// by its matter, unlinked on that matter's page.
  final bool mini;
}

/// A titled card of the page with its buttons on the title row.
class _Block extends StatelessWidget {
  const _Block({
    required this.title,
    this.count = '',
    this.actions = const [],
    required this.children,
  });

  final String title;

  /// Beside the title, quieter.
  final String count;
  final List<Widget> actions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        if (count.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(count, style: theme.textTheme.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  ...actions,
                ],
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A child of a lazy list kept alive while scrolled away: the matter's chat
/// box, whose talk would otherwise start again (A34 D2), and Historia with
/// its field.
class _KeptAlive extends StatefulWidget {
  const _KeptAlive({super.key, required this.child});

  final Widget child;

  @override
  State<_KeptAlive> createState() => _KeptAliveState();
}

class _KeptAliveState extends State<_KeptAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
