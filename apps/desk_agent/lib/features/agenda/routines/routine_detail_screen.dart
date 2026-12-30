import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/routines/routine_steps.dart';
import 'package:desk_agent/features/agenda/routines/routine_words.dart';
import 'package:desk_agent/features/agenda/routines/routines_providers.dart';
import 'package:desk_agent/features/agenda/routines/routines_screen.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/files/owner_files_card.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/section_view.dart';

/// A routine's page (A10): its term, steps and ticks, and its actions —
/// Edytuj, Wstrzymaj / Wznów, Zakończ (a recurring one, after a chosen last
/// day), Do archiwum; a one-off or some-day one is ticked here; a tick in the
/// history is undone with Cofnij.
class RoutineDetailScreen extends ConsumerWidget {
  const RoutineDetailScreen({
    super.key,
    required this.routineId,
    this.fromMatterId,
    this.edit = false,
  });

  /// Opens its form at once, when it may be edited (E on its row, Z7 D1).
  final bool edit;

  final String routineId;

  /// The matter whose page opened this one (A34 D3): its link goes back.
  final String? fromMatterId;

  Future<void> _act(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(RoutinesRepository) call,
    String done,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await call(ref.read(routinesRepositoryProvider));
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    } on RoutinesException catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    }
    ref.invalidate(routineDetailProvider(routineId));
    ref.invalidate(routinesProvider);
  }

  Future<void> _end(BuildContext context, WidgetRef ref) async {
    final now = ref.read(routinesClockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(
      context: context,
      helpText: 'Ostatni dzień rutyny',
      initialDate: today,
      firstDate: today,
      lastDate: DateTime(today.year + 5),
    );
    if (day == null || !context.mounted) return;
    final last = formatRoutineDay(day);
    await _act(
      context,
      ref,
      (r) => r.editRoutine(routineId, RoutinePatch.endAfter(last)),
      'Kończy się po $last',
    );
  }

  Future<void> _archive(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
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
    if (ok != true || !context.mounted) return;
    await _act(
      context,
      ref,
      (r) => r.archiveRoutine(routineId),
      'W archiwum: $name',
    );
  }

  // ⌘R reads the routine again (A29).
  @override
  Widget build(BuildContext context, WidgetRef ref) => OpeningWatch(
    kind: OpenedKind.commitment,
    id: routineId,
    child: ShortcutScope(
      onRefresh: () => ref.invalidate(routineDetailProvider(routineId)),
      onEdit: _editable(ref)
          ? () => openRoutineForm(context, ref, editId: routineId)
          : null,
      child: _OnceReady(
        ready: edit && _editable(ref),
        run: () => openRoutineForm(context, ref, editId: routineId),
        child: _page(context, ref),
      ),
    ),
  );

  /// An ended or archived one is not edited, as "Edytuj" is not shown.
  bool _editable(WidgetRef ref) {
    final d = ref.watch(routineDetailProvider(routineId)).valueOrNull;
    return d != null && endBadgePl(d.routine) == null;
  }

  Widget _page(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(routineDetailProvider(routineId));
    // Taken now: the talk may close after this page is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    return Scaffold(
      appBar: AppBar(
        title: Text(detail.valueOrNull?.routine.name ?? 'Rutyna'),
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
          if (detail.valueOrNull case final d?
              when endBadgePl(d.routine) == null)
            TextButton.icon(
              key: const Key('routine-edit'),
              onPressed: () => openRoutineForm(context, ref, editId: routineId),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edytuj'),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: detail.when(
        // Read again after a word on a row, the page stays.
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => SectionError(
          message: '$e',
          onRetry: () => ref.invalidate(routineDetailProvider(routineId)),
        ),
        data: (d) => _body(context, ref, d.routine, d.ticks),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    Routine r,
    List<RoutineOccurrence> ticks,
  ) {
    final theme = Theme.of(context);
    // Taken now: the matter's page may close after this page is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    final today = formatRoutineDay(ref.read(routinesClockProvider)());
    final badge = endBadgePl(r);
    final live = badge == null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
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
            Text(
              describeRoutinePl(r, today: today),
              style: theme.textTheme.titleMedium,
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
                      context,
                      ref,
                      (repo) => repo.resolve(routineId, OccurrenceStatus.done),
                      'Zrobione: ${r.name}',
                    ),
                    icon: const Icon(Icons.check),
                    label: const Text('Zrobione'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('routine-skip'),
                    onPressed: () => _act(
                      context,
                      ref,
                      (repo) =>
                          repo.resolve(routineId, OccurrenceStatus.skipped),
                      'Pominięte: ${r.name}',
                    ),
                    icon: const Icon(Icons.redo),
                    label: const Text('Pomiń'),
                  ),
                ],
                if (live && r.status == RoutineStatus.active)
                  OutlinedButton.icon(
                    key: const Key('routine-pause'),
                    onPressed: () => _act(
                      context,
                      ref,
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
                      context,
                      ref,
                      (repo) => repo.activateRoutine(routineId),
                      'Wznowiona',
                    ),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Wznów'),
                  ),
                if (live && r.isRecurring)
                  OutlinedButton.icon(
                    key: const Key('routine-end'),
                    onPressed: () => _end(context, ref),
                    icon: const Icon(Icons.event_busy),
                    label: const Text('Zakończ…'),
                  ),
                if (r.status != RoutineStatus.archived)
                  OutlinedButton.icon(
                    key: const Key('routine-archive'),
                    onPressed: () => _archive(context, ref, r.name),
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: const Text('Do archiwum'),
                  ),
              ],
            ),
            CommitmentProgress(routineId: routineId),
            if (r.steps.isNotEmpty) ...[
              const SizedBox(height: 24),
              RoutineSteps(
                routine: r,
                live: live,
                onEdit: live
                    ? () => openRoutineForm(context, ref, editId: routineId)
                    : null,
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
                    context,
                    ref,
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
    );
  }
}

/// Runs [run] once, after the first frame with [ready].
class _OnceReady extends StatefulWidget {
  const _OnceReady({
    required this.ready,
    required this.run,
    required this.child,
  });

  final bool ready;
  final VoidCallback run;
  final Widget child;

  @override
  State<_OnceReady> createState() => _OnceReadyState();
}

class _OnceReadyState extends State<_OnceReady> {
  var _ran = false;

  @override
  Widget build(BuildContext context) {
    if (widget.ready && !_ran) {
      _ran = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Not over another page opened while this one was read.
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
          widget.run();
        }
      });
    }
    return widget.child;
  }
}
