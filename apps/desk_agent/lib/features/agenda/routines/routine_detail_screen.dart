import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart' show SubmitScope;
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/routines/routine_draft.dart';
import 'package:desk_agent/features/agenda/routines/routine_fields.dart';
import 'package:desk_agent/features/agenda/routines/routine_form_controller.dart';
import 'package:desk_agent/features/agenda/routines/routine_steps.dart';
import 'package:desk_agent/features/agenda/routines/routine_words.dart';
import 'package:desk_agent/features/agenda/routines/routines_providers.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/files/owner_files_card.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/section_view.dart';

/// A routine's page (A10): its term, steps and ticks, and its actions —
/// Wstrzymaj / Wznów, Zakończ (a recurring one, after a chosen last
/// day), Do archiwum; a one-off or some-day one is ticked here; a tick in the
/// history is undone with Cofnij.
///
/// It is also where it is edited (Z8 D2): the name, the description, the term
/// and the steps are fields; "Zapisz" (⌘S, ⌘↩) shows once something changed,
/// and leaving with unsaved changes asks first. One that ended or is in the
/// archive is only shown.
class RoutineDetailScreen extends ConsumerStatefulWidget {
  const RoutineDetailScreen({
    super.key,
    required this.routineId,
    this.fromMatterId,
    this.edit = false,
  });

  /// Opens with the cursor in the name, when it may be edited (E on its row,
  /// Z7 D1).
  final bool edit;

  final String routineId;

  /// The matter whose page opened this one (A34 D3): its link goes back.
  final String? fromMatterId;

  @override
  ConsumerState<RoutineDetailScreen> createState() =>
      _RoutineDetailScreenState();
}

class _RoutineDetailScreenState extends ConsumerState<RoutineDetailScreen> {
  final _draft = RoutineDraft();
  final _nameFocus = FocusNode(debugLabel: 'routine name');
  final _progressFocus = FocusNode(debugLabel: 'progress');
  late final StateController<Map<Object, String>> _unsaved;
  bool _marked = false;
  late bool _toName = widget.edit;

  /// The term's fields are open under its line.
  bool _termOpen = false;
  String? _problem;

  String get routineId => widget.routineId;
  String? get fromMatterId => widget.fromMatterId;

  DateTime get _today {
    final now = ref.read(routinesClockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  RoutineFormController get _controller =>
      ref.read(routineFormControllerProvider(routineId).notifier);

  @override
  void initState() {
    super.initState();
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
    if (_marked) Future.microtask(() => markUnsaved(_unsaved, this, null));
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
    if (dirty == _marked) return;
    _marked = dirty;
    final name = _draft.base?.name;
    // Not during a build or a dispose: a provider is not changed there.
    Future.microtask(() => markUnsaved(_unsaved, this, dirty ? name : null));
  }

  void _changed() => setState(() {
    _draft.invalid = null;
    _problem = null;
    _controller.clearErrorField();
  });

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
  Future<bool> _save() async {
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
    final sent = _draft.values;
    final controller = _controller;
    final saved = await saveAskingForOwedDay(
      context,
      controller,
      () => controller.save(input, old: base),
    );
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
    ref.invalidate(routineDetailProvider(routineId));
    ref.invalidate(routinesProvider);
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
  Future<bool> _settled() async {
    if (!_draft.dirty) return true;
    final choice = await showDialog<bool>(
      context: context,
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
  }) async {
    // Closed, it is no longer edited: what is unsaved is settled first.
    if (closes && !await _settled()) return;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // The lists are read again also when the page was left meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await call(ref.read(routinesRepositoryProvider));
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    } on RoutinesException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    }
    container
      ..invalidate(routineDetailProvider(routineId))
      ..invalidate(routinesProvider);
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

  // ⌘R reads the routine again (A29); ⌘S and ⌘↩ save (Z8 D3).
  @override
  Widget build(BuildContext context) {
    final saving = ref.watch(routineFormControllerProvider(routineId)).saving;
    final save = _draft.dirty && !saving ? _save : null;
    return OpeningWatch(
      kind: OpenedKind.commitment,
      id: routineId,
      child: PopScope(
        canPop: !_draft.dirty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (await _settled() && context.mounted) Navigator.of(context).pop();
        },
        child: ShortcutScope(
          onRefresh: () => ref.invalidate(routineDetailProvider(routineId)),
          onEdit: _editable ? _focusName : null,
          onSave: save,
          // What was done, as before the page had other fields; from there
          // ⌘L goes on to the next one.
          onFocusField: () => _progressFocus.context != null
              ? _progressFocus.requestFocus()
              : _focusName(),
          child: SubmitScope(
            onSubmit: save,
            child: _page(context, save, saving),
          ),
        ),
      ),
    );
  }

  /// An ended or archived one is not edited, unless it ended elsewhere while
  /// the owner was writing: the text stays until saved or dropped.
  bool get _editable {
    final d = ref.watch(routineDetailProvider(routineId)).valueOrNull;
    return d != null && (endBadgePl(d.routine) == null || _draft.dirty);
  }

  Widget _page(BuildContext context, VoidCallback? save, bool saving) {
    final detail = ref.watch(routineDetailProvider(routineId));
    // Taken now: the talk may close after this page is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    return Scaffold(
      appBar: AppBar(
        // The name is the first field of the page.
        title: Text(
          _editable
              ? (detail.requireValue.routine.isRecurring ? 'Rutyna' : 'Zadanie')
              : detail.valueOrNull?.routine.name ?? 'Rutyna',
        ),
        actions: [
          // A talk with the agent about this commitment (A28 D6; the
          // owner's "w zadaniu nie mogę rozpocząć rozmowy z agentem"): a new
          // thread beside the rail, in its matter when it has one, with the
          // line naming it in the field, as "Porozmawiaj" on a row (A23).
          if (detail.valueOrNull case final d?)
            TextButton.icon(
              key: const Key('routine-talk'),
              onPressed: () => requestPage(
                ref,
                TalkPageRequest(
                  text: talkLine(d.routine.name),
                  matterId: d.routine.matterId,
                  matterTitle: d.routine.matterTitle,
                  onClosed: () =>
                      container.invalidate(routineDetailProvider(routineId)),
                ),
              ),
              icon: const Icon(Icons.forum_outlined),
              label: const Text('Porozmawiaj'),
            ),
          if (_draft.dirty) ...[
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
          const SizedBox(width: 12),
        ],
      ),
      body: detail.when(
        // Read again after a word on a row, the page stays.
        skipLoadingOnReload: true,
        // Nor does it go with unsaved text on it when a read fails.
        skipError: _draft.dirty,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => SectionError(
          message: '$e',
          onRetry: () => ref.invalidate(routineDetailProvider(routineId)),
        ),
        data: (d) => Column(
          children: [
            // Above the scrolled part, so a refusal is always seen.
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(
                  problem,
                  key: const Key('routine-problem'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(child: _body(context, d.routine, d.ticks)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Routine r, List<RoutineOccurrence> ticks) {
    final theme = Theme.of(context);
    // Taken now: the matter's page may close after this page is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    final today = formatRoutineDay(ref.read(routinesClockProvider)());
    final badge = endBadgePl(r);
    final live = badge == null;
    final editable = _editable;
    final marked =
        _draft.invalid ??
        ref.watch(routineFormControllerProvider(routineId)).errorField;
    final about = r.description ?? '';
    // Not a lazy list: the fields are there for ⌘L and E wherever the page
    // is scrolled.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (editable) ...[
                RoutineNameField(
                  draft: _draft,
                  focusNode: _nameFocus,
                  style: theme.textTheme.titleLarge,
                  marked: marked == RoutineFormField.name,
                  onChanged: _changed,
                ),
                // An older personal-agent would drop it unsaid.
                if (_draft.base?.description != null) ...[
                  const SizedBox(height: 12),
                  RoutineDescriptionField(draft: _draft, onChanged: _changed),
                ],
                const SizedBox(height: 12),
              ] else if (about.isNotEmpty) ...[
                SelectableText(
                  about,
                  key: const Key('routine-description-text'),
                ),
                const SizedBox(height: 12),
              ],
              Text(kindLabel(r.kind), style: theme.textTheme.labelLarge),
              // Its matter, as a link to the matter's page with this task
              // chosen; back to that page when it opened this one (A34 D3,
              // the owner's "widok zobowiązania ze sprawy powinien
              // przynajmniej do tej sprawy linkować").
              if (r.matterId case final matterId? when matterId.isNotEmpty)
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
                        onOpen: matterId == fromMatterId
                            ? () => Navigator.of(context).maybePop()
                            : null,
                        // The container, not this page's ref: the page may
                        // be gone when the matter's page closes.
                        onClosed: () => container.invalidate(
                          routineDetailProvider(routineId),
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 4),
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
                    key: ValueKey(_draft.filled),
                    draft: _draft,
                    today: _today,
                    marked: marked,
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
                  if (badge != null && r.status != RoutineStatus.archived)
                    badge,
                  if (r.isRecurring)
                    r.missed == RoutineMissed.waits
                        ? 'pominięty dzień czeka'
                        : 'pominięty dzień przepada',
                  if (r.nextDue != null) 'następny: ${r.nextDue}',
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
              if (r.moved case final m?) MovedLine(m),
              // PA's own triage has no kind; an ended one needs none.
              if (live && !r.isTriage)
                NatureSection(
                  subject: NatureSubject.commitment,
                  id: r.id,
                  nature: r.nature,
                )
              else
                const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (live &&
                      !r.isRecurring &&
                      r.status == RoutineStatus.active) ...[
                    FilledButton.tonalIcon(
                      key: const Key('routine-done'),
                      onPressed: () => _act(
                        (repo) =>
                            repo.resolve(routineId, OccurrenceStatus.done),
                        'Zrobione: ${r.name}',
                        closes: true,
                      ),
                      icon: const Icon(Icons.check),
                      label: const Text('Zrobione'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('routine-skip'),
                      onPressed: () => _act(
                        (repo) =>
                            repo.resolve(routineId, OccurrenceStatus.skipped),
                        'Pominięte: ${r.name}',
                        closes: true,
                      ),
                      icon: const Icon(Icons.redo),
                      label: const Text('Pomiń'),
                    ),
                  ],
                  if (live && r.status == RoutineStatus.active)
                    OutlinedButton.icon(
                      key: const Key('routine-pause'),
                      onPressed: () => _act(
                        (repo) => repo.pauseRoutine(routineId),
                        'Wstrzymana',
                      ),
                      icon: const Icon(Icons.pause),
                      label: const Text('Wstrzymaj'),
                    ),
                  if (live && r.status == RoutineStatus.paused)
                    OutlinedButton.icon(
                      key: const Key('routine-resume'),
                      onPressed: () => _act(
                        (repo) => repo.activateRoutine(routineId),
                        'Wznowiona',
                      ),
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
              ),
              CommitmentProgress(
              routineId: routineId,
              focusNode: _progressFocus,
            ),
              if (editable || r.steps.isNotEmpty) ...[
                const SizedBox(height: 24),
                RoutineSteps(
                  routine: r,
                  live: live,
                  draft: editable ? _draft : null,
                  onChanged: _changed,
                ),
              ],
              const SizedBox(height: 24),
              // Its folder in matters (F5), inside its matter's when it has
              // one, else in _loose.
              OwnerFilesCard(owner: CommitmentFilesOwner(routineId)),
              const SizedBox(height: 8),
              Text('Historia', style: theme.textTheme.titleSmall),
              if (ticks.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Jeszcze nic nie odhaczono.'),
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
                    t.status == OccurrenceStatus.skipped
                        ? 'pominięte'
                        : 'zrobione',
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
          ),
        ),
      ),
    );
  }
}
