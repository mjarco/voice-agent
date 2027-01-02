import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/features/common/mention_text.dart';
import 'package:desk_agent/features/common/needs.dart';
import 'package:desk_agent/features/common/not_done.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart' show SubmitScope;
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/panel_sizes.dart';
import 'package:desk_agent/features/common/routines/routine_draft.dart';
import 'package:desk_agent/features/common/routines/routine_fields.dart';
import 'package:desk_agent/features/common/routines/routine_form_controller.dart';
import 'package:desk_agent/features/common/routines/routine_steps.dart';
import 'package:desk_agent/features/common/routines/routine_words.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/files/owner_files_card.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';

typedef _Detail = ({
  Routine routine,
  List<RoutineOccurrence> ticks,
  List<Postponement> moves,
});

/// A task or a routine edited in place (Z8, Z10): its unsaved text, its save
/// and what can be done with it, for its page and for the preview on a
/// matter's page. [builder] lays it out.
class RoutineEditor extends ConsumerStatefulWidget {
  const RoutineEditor({
    super.key,
    required this.routineId,
    required this.builder,
    this.fromMatterId,
    this.edit = false,
    this.onStored,
    this.onDirtyChanged,
  });

  final String routineId;
  final Widget Function(BuildContext context, RoutineEditorState editor)
  builder;

  /// The matter whose page opened this one (A34 D3): its link goes back.
  final String? fromMatterId;

  /// Opens with the cursor in the name, when it may be edited.
  final bool edit;

  /// Something of it was stored: a list showing it is read again.
  final VoidCallback? onStored;

  /// It has unsaved text now, or no more.
  final VoidCallback? onDirtyChanged;

  @override
  ConsumerState<RoutineEditor> createState() => RoutineEditorState();
}

class RoutineEditorState extends ConsumerState<RoutineEditor> {
  final _draft = RoutineDraft();
  final _nameFocus = FocusNode(debugLabel: 'routine name');
  final _progressFocus = FocusNode(debugLabel: 'progress');
  late final StateController<Map<Object, String>> _unsaved;
  bool _told = false;
  bool _toName = false;

  /// The save on its way.
  Future<bool>? _saving;

  /// The term's fields are open under its line.
  bool _termOpen = false;
  String? _problem;

  String get routineId => widget.routineId;

  DateTime get _today {
    final now = ref.read(routinesClockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  RoutineFormController get _controller =>
      ref.read(routineFormControllerProvider(routineId).notifier);

  @override
  void initState() {
    super.initState();
    _toName = widget.edit;
    _unsaved = ref.read(unsavedEditsProvider.notifier);
    var ready = false;
    ref.listenManual(routineDetailProvider(routineId), (_, next) {
      final d = next.valueOrNull;
      // While it is read again the old one is still there: not to be taken
      // over what was just saved.
      if (d == null || next.isLoading || next.hasError) return;
      void take() => _draft.take(d.routine, _today);
      ready ? setState(take) : take();
      if (_toName) _focusNameOnce(d.routine);
    }, fireImmediately: true);
    ready = true;
  }

  @override
  void dispose() {
    if (_told) Future.microtask(() => markUnsaved(_unsaved, this, null));
    _draft.dispose();
    _nameFocus.dispose();
    _progressFocus.dispose();
    super.dispose();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    // Tells the shell the page holds unsaved text, so a switch of sections or
    // ⌘W does not drop it (Back asks through the PopScope).
    final dirty = _draft.dirty;
    if (dirty == _told) return;
    _told = dirty;
    final name = _draft.base?.name;
    // Not during a build or a dispose: a provider is not changed there.
    final told = widget.onDirtyChanged;
    Future.microtask(() {
      markUnsaved(_unsaved, this, dirty ? name : null);
      told?.call();
    });
  }

  void _changed() => setState(() {
    _draft.invalid = null;
    _problem = null;
    _controller.clearErrorField();
  });

  /// The cursor to the name (E), once the task is read.
  void edit() {
    final d = ref.read(routineDetailProvider(routineId)).valueOrNull;
    if (d == null) {
      _toName = true;
    } else if (editable) {
      _focusName();
    }
  }

  void _focusName() {
    _draft.name.selection = TextSelection.collapsed(
      offset: _draft.name.text.length,
    );
    _nameFocus.requestFocus();
  }

  void _focusNameOnce(Routine r) {
    _toName = false;
    if (endBadgePl(r) != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Not from under another page opened while this one was read.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) _focusName();
    });
  }

  /// Saves what changed; true once it is stored.
  Future<bool> _save() {
    final save = _saving = _store();
    return save.whenComplete(() {
      if (identical(_saving, save)) _saving = null;
    });
  }

  Future<bool> _store() async {
    final base = _draft.base;
    if (base == null ||
        ref.read(routineFormControllerProvider(routineId)).saving) {
      return false;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    final (input, problem) = _draft.input(_today);
    if (input == null) {
      _refused(problem, _draft.invalid);
      return false;
    }
    setState(() => _problem = null);
    final sent = _draft.sending;
    final controller = _controller;
    // The lists are read again also when the page was left meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    final stored = widget.onStored;
    final saved = await saveAskingForOwedDay(
      context,
      controller,
      () => controller.save(input, old: base),
    );
    if (saved != null) {
      container
        ..invalidate(routineDetailProvider(routineId))
        ..invalidate(routinesProvider);
      stored?.call();
    }
    if (!mounted) return false;
    if (saved == null) {
      _refused(controller.current.error, controller.current.errorField);
      return false;
    }
    setState(() {
      _draft.saved(saved, _today, sent: sent);
      if (!_draft.dirty) _termOpen = false;
    });
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Zapisano')));
    return true;
  }

  /// Shows why it was not saved, with the term's fields open when it is
  /// about one of them.
  void _refused(String? problem, RoutineFormField? field) => setState(() {
    _problem = problem;
    if (field != null && field != RoutineFormField.name) _termOpen = true;
  });

  void _discard() {
    final r = ref.read(routineDetailProvider(routineId)).valueOrNull?.routine;
    setState(() {
      _draft.reset(r ?? _draft.base!, _today);
      _termOpen = false;
      _problem = null;
      _controller.clearErrorField();
    });
  }

  /// Asks what to do with unsaved changes before the page is left or the
  /// commitment closed; true when nothing unsaved is left.
  Future<bool> settled() async {
    // A save on its way may leave nothing to ask about.
    await _saving;
    if (!mounted || !_draft.dirty) return true;
    final choice = await showDialog<bool>(
      context: context,
      // The second click of a double click is no answer.
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        key: const Key('routine-unsaved'),
        title: const Text('Niezapisane zmiany'),
        content: Text('Zapisać zmiany w „${_draft.base!.name}”?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(),
            child: const Text('Wróć'),
          ),
          TextButton(
            key: const Key('routine-unsaved-discard'),
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Odrzuć'),
          ),
          FilledButton(
            key: const Key('routine-unsaved-save'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Zapisz'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return false;
    if (choice) return await _save() && !_draft.dirty;
    _discard();
    return true;
  }

  Future<void> _act(
    Future<void> Function(RoutinesRepository) call,
    String done, {
    bool closes = false,
    Future<void> Function(RoutinesRepository)? undo,
  }) async {
    // Closed, it is no longer edited: what is unsaved is settled first.
    if (closes && !await settled()) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // The lists are read again also when the page was left meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    final repo = ref.read(routinesRepositoryProvider);
    final stored = widget.onStored;
    void reread() {
      container
        ..invalidate(routineDetailProvider(routineId))
        ..invalidate(routinesProvider);
      stored?.call();
    }

    try {
      await call(repo);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(done),
            persist: false,
            action: undo == null
                ? null
                : SnackBarAction(
                    key: const Key('routine-undo'),
                    label: 'Cofnij',
                    // The page may be gone by then: the undo still goes out.
                    onPressed: () async {
                      try {
                        await undo(repo);
                      } on Object catch (e) {
                        messenger.showSnackBar(
                          SnackBar(content: Text('Nie cofnięto: $e')),
                        );
                      }
                      reread();
                    },
                  ),
          ),
        );
    } on RoutinesException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    }
    reread();
  }

  /// Ticks it off as [status], with Cofnij: a one-off or someday task whole,
  /// a routine for its owed or today's day.
  Future<void> _resolve(Routine r, OccurrenceStatus status) {
    final day = r.isRecurring ? r.nextDue : null;
    final other = day != null && day != formatRoutineDay(_today)
        ? ' ($day)'
        : '';
    return _act(
      (repo) => repo.resolve(routineId, status, scheduledFor: day),
      status == OccurrenceStatus.done
          ? 'Zrobione: ${r.name}$other'
          : 'Pominięte: ${r.name}$other',
      closes: !r.isRecurring,
      undo: (repo) => repo.unresolve(routineId, scheduledFor: day),
    );
  }

  Future<void> _end() async {
    final now = ref.read(routinesClockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(
      context: context,
      helpText: 'Ostatni dzień rutyny',
      initialDate: today,
      firstDate: today,
      lastDate: DateTime(today.year + 5),
    );
    if (day == null || !mounted) return;
    final last = formatRoutineDay(day);
    await _act(
      (r) => r.editRoutine(routineId, RoutinePatch.endAfter(last)),
      'Kończy się po $last',
    );
  }

  Future<void> _archive(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Do archiwum?'),
        content: Text('„$name” zniknie z agendy i z listy aktywnych.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            key: const Key('routine-archive-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Do archiwum'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _act(
      (r) => r.archiveRoutine(routineId),
      'W archiwum: $name',
      closes: true,
    );
  }

  bool get dirty => _draft.dirty;
  bool get saving => ref.watch(routineFormControllerProvider(routineId)).saving;

  /// The save, when there is something to save.
  VoidCallback? get save => dirty && !saving ? _save : null;

  /// An ended or archived one is not edited, unless it ended elsewhere while
  /// the owner was writing: the text stays until saved or dropped.
  bool get editable {
    final d = ref.watch(routineDetailProvider(routineId)).valueOrNull;
    return d != null && (endBadgePl(d.routine) == null || _draft.dirty);
  }

  /// ⌘L: what was done, as before the page had other fields; from there ⌘L
  /// goes on to the next one.
  void focusField() => _progressFocus.context != null
      ? _progressFocus.requestFocus()
      : _focusName();

  /// Why it was not saved; to be drawn above what scrolls.
  Widget problemLine(BuildContext context, EdgeInsets padding) =>
      _problem == null
      ? const SizedBox.shrink()
      : Padding(
          padding: padding,
          child: Text(
            _problem!,
            key: const Key('routine-problem'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        );

  /// "Odrzuć zmiany" and "Zapisz", once something changed.
  /// [compact] where there is little room.
  List<Widget> saveButtons({bool compact = false}) => [
    if (dirty && compact) ...[
      IconButton(
        key: const Key('routine-discard'),
        tooltip: 'Odrzuć zmiany',
        onPressed: saving ? null : _discard,
        icon: const Icon(Icons.undo, size: 18),
      ),
      Tooltip(
        message: '⌘S',
        child: FilledButton(
          key: const Key('routine-save'),
          onPressed: save,
          child: const Text('Zapisz'),
        ),
      ),
    ] else if (dirty) ...[
      TextButton(
        key: const Key('routine-discard'),
        onPressed: saving ? null : _discard,
        child: const Text('Odrzuć zmiany'),
      ),
      const SizedBox(width: 8),
      FilledButton(
        key: const Key('routine-save'),
        onPressed: save,
        child: const Text('Zapisz (⌘S)'),
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      if (await settled() && context.mounted) Navigator.of(context).pop();
    },
    child: SubmitScope(onSubmit: save, child: widget.builder(context, this)),
  );

  /// It can be ticked now: a routine only for a day that has come.
  bool _tickable(Routine r) {
    if (endBadgePl(r) != null || r.status != RoutineStatus.active) return false;
    if (!r.isRecurring) return true;
    final next = r.nextDue;
    return next != null && next.compareTo(formatRoutineDay(_today)) <= 0;
  }

  /// The name, to write or only to read; [until] is shown while it is read.
  Widget nameField(
    BuildContext context, {
    TextStyle? style,
    String until = '',
  }) {
    final r = ref.watch(routineDetailProvider(routineId)).valueOrNull?.routine;
    if (!editable) {
      return Text(
        r?.name ?? until,
        key: const Key('routine-name-text'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return RoutineNameField(
      draft: _draft,
      focusNode: _nameFocus,
      style: style,
      marked: _marked(RoutineFormField.name),
      onChanged: _changed,
    );
  }

  RoutineFormField? get _invalid =>
      _draft.invalid ??
      ref.watch(routineFormControllerProvider(routineId)).errorField;

  bool _marked(RoutineFormField field) => _invalid == field;

  /// Everything of the task under its name for the preview on a matter's page,
  /// in the owner's order (Z10): what to do with it, what moved, then what it
  /// is. Its files and its history are left to the page.
  Widget body(BuildContext context) => _read(context, (d) {
    final r = d.routine;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _actions(r),
        _progress(),
        if (r.moved case final m?) MovedLine(m),
        const SizedBox(height: 16),
        ..._term(context, r, whole: false),
        ..._description(r),
        ..._steps(r),
        ..._needs(r),
      ],
    );
  });

  /// The task's page (Z13): four facts on top; the task itself on the left,
  /// its term, the talk about it ([chat]) and its history on the right.
  Widget page(BuildContext context, {Widget? chat}) => _read(context, (d) {
    final r = d.routine;
    final theme = Theme.of(context);
    // Each part keeps its state (what is typed) when the window narrows and
    // the two columns become one.
    Widget kept(String part, Widget child) => KeyedSubtree(
      key: _parts.putIfAbsent(part, () => GlobalKey(debugLabel: part)),
      child: child,
    );
    return SignalColumns(
      name: 'task',
      rightFlex: 13,
      top: [_tiles(context, r)],
      left: [
        kept(
          'task',
          SignalCard(
            color: kindColor(context, r.nature?.kind ?? ''),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (editable) ...[
                  nameField(context, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 12),
                ],
                _actions(r, filled: true),
                _progress(),
                const SizedBox(height: 16),
                ..._description(r),
                ..._steps(r),
                ..._needs(r),
              ],
            ),
          ),
        ),
        // Its folder in matters (F5), inside its matter's when it has
        // one, else in _loose.
        kept(
          'files',
          OwnerFilesWithPreview(owner: CommitmentFilesOwner(routineId)),
        ),
      ],
      right: [
        kept(
          'term',
          SectionCard(
            icon: Icons.edit_calendar_outlined,
            title: 'Termin i powtarzanie',
            children: [
              const SizedBox(height: 8),
              ..._term(context, r, whole: true),
            ],
          ),
        ),
        if (chat != null)
          kept(
            'chat',
            Padding(
              padding: EdgeInsets.zero,
              // Its field is in sight in a window of the default size.
              child: ResizableHeight(
                name: 'task.chat',
                initial: MediaQuery.textScalerOf(context)
                    .scale(330)
                    .clamp(330, 420)
                    .toDouble(),
                min: 220,
                child: chat,
              ),
            ),
          ),
        kept('history', _history(d)),
      ],
    );
  });

  final _parts = <String, GlobalKey>{};

  Widget _read(
    BuildContext context,
    Widget Function(_Detail d) content,
  ) => ref
      .watch(routineDetailProvider(routineId))
      .when(
        // Read again after a word on a row, the page stays.
        skipLoadingOnReload: true,
        // Nor does it go with unsaved text on it when a read fails.
        skipError: _draft.dirty,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => SectionError(
          message: '$e',
          onRetry: () => ref.invalidate(routineDetailProvider(routineId)),
        ),
        data: content,
      );

  Widget _tiles(BuildContext context, Routine r) {
    final live = endBadgePl(r) == null && r.status == RoutineStatus.active;
    final term = shortTermPl(r, _today);
    final late = live
        ? Lateness.ofNature(overdue: term.passed, nature: r.nature)
        : Lateness.none;
    final kind = r.nature?.kind ?? '';
    final guessed = r.nature?.kindGuessed ?? false;
    final done = r.steps.where((s) => s.done).length;
    final counted = r.steps.any((s) => s.id != null);
    final moved = r.moved;
    return SignalTiles(
      tiles: [
        SignalTile(
          key: const Key('routine-tile-term'),
          icon: Icons.schedule,
          label: 'Termin',
          value: term.line,
          tone: lateTone(late),
        ),
        SignalTile(
          key: const Key('routine-tile-kind'),
          icon: kindIcon(kind),
          label: 'Rodzaj',
          value: kind.isEmpty
              ? 'nie podano'
              : '${r.nature!.kindLabel}${guessed ? ' ?' : ''}',
        ),
        SignalTile(
          key: const Key('routine-tile-steps'),
          icon: Icons.checklist,
          label: 'Kroki',
          value: r.steps.isEmpty
              ? 'bez kroków'
              : counted
              ? '$done z ${r.steps.length}'
              : '${r.steps.length}',
        ),
        SignalTile(
          key: const Key('routine-tile-moved'),
          icon: Icons.trending_up,
          label: 'Ruszone',
          // PA's "ruszone wczoraj: …" under the tile's own word.
          value: moved == null
              ? 'nie w tym tygodniu'
              : moved.line.replaceFirst(RegExp('^ruszone '), ''),
          tone: moved == null ? SignalTone.none : SignalTone.moved,
        ),
      ],
    );
  }

  /// [filled] on the page: the first thing to do stands out.
  Widget _actions(Routine r, {bool filled = false}) {
    final live = endBadgePl(r) == null;
    final done = filled ? FilledButton.icon : FilledButton.tonalIcon;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (_tickable(r)) ...[
          done(
            key: const Key('routine-done'),
            onPressed: () => _resolve(r, OccurrenceStatus.done),
            icon: const Icon(Icons.check),
            label: const Text('Zrobione'),
          ),
          // PA's own triage is put off as a triage, not as a task.
          if (!r.isTriage)
            NotDoneButton(
              key: const Key('routine-skip'),
              routineId: r.id,
              name: r.name,
              kind: r.kind,
              scheduledFor: r.isRecurring ? r.nextDue : r.dueOn,
              labelled: true,
              before: r.isRecurring ? null : settled,
              onStored: widget.onStored,
            ),
        ],
        if (live && r.status == RoutineStatus.active)
          OutlinedButton.icon(
            key: const Key('routine-pause'),
            onPressed: () =>
                _act((repo) => repo.pauseRoutine(routineId), 'Wstrzymana'),
            icon: const Icon(Icons.pause),
            label: const Text('Wstrzymaj'),
          ),
        if (live && r.status == RoutineStatus.paused)
          OutlinedButton.icon(
            key: const Key('routine-resume'),
            onPressed: () =>
                _act((repo) => repo.activateRoutine(routineId), 'Wznowiona'),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Wznów'),
          ),
        if (live && r.isRecurring)
          OutlinedButton.icon(
            key: const Key('routine-end'),
            onPressed: () => _end(),
            icon: const Icon(Icons.event_busy),
            label: const Text('Zakończ…'),
          ),
        if (r.status != RoutineStatus.archived)
          OutlinedButton.icon(
            key: const Key('routine-archive'),
            onPressed: () => _archive(r.name),
            icon: const Icon(Icons.inventory_2_outlined),
            label: const Text('Do archiwum'),
          ),
      ],
    );
  }

  Widget _progress() =>
      CommitmentProgressField(routineId: routineId, focusNode: _progressFocus);

  /// When it is due and to what it belongs. [whole] on its page, which names
  /// its matter also when that matter's page opened it.
  List<Widget> _term(BuildContext context, Routine r, {required bool whole}) {
    final theme = Theme.of(context);
    // Taken now: the matter's page may close after this page is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    final today = formatRoutineDay(ref.read(routinesClockProvider)());
    final badge = endBadgePl(r);
    return [
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(
            describeRoutinePl(r, today: today),
            style: theme.textTheme.titleMedium,
          ),
          if (editable)
            TextButton(
              key: const Key('routine-term'),
              onPressed: () => setState(() => _termOpen = !_termOpen),
              child: Text(_termOpen ? 'Zwiń termin' : 'Zmień termin'),
            ),
        ],
      ),
      if (editable && _termOpen)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: RoutineTermFields(
            draft: _draft,
            today: _today,
            marked: _invalid,
            onChanged: _changed,
          ),
        ),
      const SizedBox(height: 4),
      Text(
        [
          switch (r.status) {
            RoutineStatus.active => 'aktywna',
            RoutineStatus.paused => 'wstrzymana',
            RoutineStatus.archived => 'w archiwum',
            RoutineStatus.matterClosed => matterClosedLabel,
          },
          if (badge != null && r.status != RoutineStatus.archived) badge,
          if (r.isRecurring)
            r.missed == RoutineMissed.waits
                ? 'pominięty dzień czeka'
                : 'pominięty dzień przepada',
          if (r.nextDue != null) 'następny: ${r.nextDue}',
        ].join(' · '),
        style: theme.textTheme.bodySmall,
      ),
      // Its matter, as a link to the matter's page with this task
      // chosen; back to that page when it opened this one (A34 D3,
      // the owner's "widok zobowiązania ze sprawy powinien
      // przynajmniej do tej sprawy linkować").
      if (r.matterId case final matterId?
          when matterId.isNotEmpty &&
              (whole || matterId != widget.fromMatterId))
        Row(
          children: [
            Text('Sprawa:', style: theme.textTheme.bodySmall),
            const SizedBox(width: 4),
            Flexible(
              child: CommitmentMatterLink(
                key: const Key('routine-matter'),
                matterId: matterId,
                matterTitle: r.matterTitle ?? '',
                taskId: routineId,
                onOpen: matterId == widget.fromMatterId
                    ? () => Navigator.of(context).maybePop()
                    : null,
                // The container, not this page's ref: the page may
                // be gone when the matter's page closes.
                onClosed: () =>
                    container.invalidate(routineDetailProvider(routineId)),
              ),
            ),
          ],
        ),
      // PA's own triage has no kind; an ended one needs none.
      if (badge == null && !r.isTriage)
        NatureSection(
          subject: NatureSubject.commitment,
          id: r.id,
          nature: r.nature,
        )
      else
        const SizedBox(height: 16),
    ];
  }

  List<Widget> _description(Routine r) {
    final about = r.description ?? '';
    return [
      // An older personal-agent would drop it unsaid.
      if (editable) ...[
        if (_draft.base?.description != null)
          RoutineDescriptionField(draft: _draft, onChanged: _changed),
      ] else if (about.isNotEmpty)
        SelectableText(about, key: const Key('routine-description-text')),
    ];
  }

  List<Widget> _steps(Routine r) => [
    if (editable || r.steps.isNotEmpty) ...[
      const SizedBox(height: 16),
      RoutineSteps(
        routine: r,
        live: endBadgePl(r) == null,
        draft: editable ? _draft : null,
        onChanged: _changed,
      ),
    ],
  ];

  /// What it needs (N2), PA's own triage nothing; then its links (N5).
  List<Widget> _needs(Routine r) => [
    if (!r.isTriage)
      NeedsPart(
        key: const Key('routine-needs'),
        kind: NeedSubjectKind.commitment,
        id: r.id,
        live: endBadgePl(r) == null,
        wrap: (part) =>
            Padding(padding: const EdgeInsets.only(top: 16), child: part),
      ),
    LinksPart(
      thing: MentionRef(MentionRef.commitment, r.id),
      wrap: (part) =>
          Padding(padding: const EdgeInsets.only(top: 16), child: part),
    ),
  ];

  Widget _history(_Detail d) {
    final r = d.routine;
    final ticks = d.ticks;
    final moves = d.moves;
    return SectionCard(
      icon: Icons.history,
      title: 'Historia',
      children: [
        CommitmentProgressEntries(routineId: routineId),
        if (ticks.isEmpty && moves.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Jeszcze nic nie odhaczono.'),
          ),
        for (final p in moves.take(30))
          ListTile(
            key: Key('postponement-${p.id}'),
            dense: true,
            leading: const Icon(Icons.edit_calendar_outlined),
            title: Text('${p.from} → ${p.to}'),
            subtitle: Text(
              ['przełożone', if (p.why.line.isNotEmpty) p.why.line].join(' · '),
            ),
          ),
        for (final t in ticks.take(30))
          ListTile(
            dense: true,
            leading: Icon(
              t.status == OccurrenceStatus.skipped
                  ? Icons.remove_circle_outline
                  : Icons.check_circle_outline,
            ),
            title: Text(t.scheduledFor),
            subtitle: Text(
              [
                t.status == OccurrenceStatus.done
                    ? 'zrobione'
                    : r.isRecurring
                    ? 'pominięte'
                    : 'odpuszczone',
                if (t.why.line.isNotEmpty) t.why.line,
              ].join(' · '),
            ),
            trailing: TextButton(
              key: Key('tick-undo-${t.scheduledFor}'),
              // A recurring routine's tick of its day; any other's only
              // tick (as the phone).
              onPressed: () => _act(
                (repo) => repo.unresolve(
                  routineId,
                  scheduledFor: r.isRecurring ? t.scheduledFor : null,
                ),
                'Cofnięte: ${t.scheduledFor}',
              ),
              child: const Text('Cofnij'),
            ),
          ),
      ],
    );
  }
}
