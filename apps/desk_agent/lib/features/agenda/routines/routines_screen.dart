import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routine_form_screen.dart';
import 'package:desk_agent/features/agenda/routines/routine_words.dart';
import 'package:desk_agent/features/agenda/routines/routines_providers.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/section_view.dart';

/// Every routine and task, in three groups — active, paused, ended — with
/// "Nowa" and pause / resume on a row (A10). Pushed from Agenda's header.
class RoutinesScreen extends ConsumerWidget {
  const RoutinesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routines = ref.watch(routinesProvider);
    // ⌘N a new one, ⌘R read again, ↑ ↓ Enter over the rows (A29).
    return ShortcutScope(
      onNew: () => openRoutineForm(context, ref),
      newLabel: 'Nowa rutyna albo zadanie',
      onRefresh: () => ref.invalidate(routinesProvider),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Rutyny i zadania'),
          actions: [
            IconButton(
              tooltip: 'Odśwież',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(routinesProvider),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                key: const Key('routines-new'),
                onPressed: () => openRoutineForm(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Nowa'),
              ),
            ),
          ],
        ),
        body: routines.when(
          // Read again after a word on a row, the page stays.
          skipLoadingOnReload: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => SectionError(
            message: '$e',
            onRetry: () => ref.invalidate(routinesProvider),
          ),
          data: (list) => _Groups(routines: list),
        ),
      ),
    );
  }
}

/// Opens the form ([editId] null: a new one) and, after a save, reads the
/// list again. Returns the saved routine.
Future<Routine?> openRoutineForm(
  BuildContext context,
  WidgetRef ref, {
  String? editId,
}) async {
  final saved = await Navigator.of(context).push<Routine>(
    MaterialPageRoute(builder: (_) => RoutineFormScreen(editId: editId)),
  );
  if (saved != null) {
    ref.invalidate(routinesProvider);
    if (editId != null) ref.invalidate(routineDetailProvider(editId));
  }
  return saved;
}

class _Groups extends StatelessWidget {
  const _Groups({required this.routines});

  final List<Routine> routines;

  @override
  Widget build(BuildContext context) {
    final live = routines.where((r) => endBadgePl(r) == null);
    final active = live.where((r) => r.status == RoutineStatus.active).toList();
    final paused = live.where((r) => r.status == RoutineStatus.paused).toList();
    final held = live
        .where((r) => r.status == RoutineStatus.matterClosed)
        .toList();
    final ended = routines.where((r) => endBadgePl(r) != null).toList();
    if (routines.isEmpty) {
      return const Center(child: Text('Nie ma jeszcze rutyn ani zadań.'));
    }
    // One list for the keys, in the order the groups stand (A29).
    var index = 0;
    Widget row(Routine r) => _Row(routine: r, index: index++);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        if (active.isNotEmpty)
          SectionCard(
            icon: Icons.play_circle_outline,
            title: 'Aktywne (${active.length})',
            children: [for (final r in active) row(r)],
          ),
        if (paused.isNotEmpty)
          SectionCard(
            icon: Icons.pause_circle_outline,
            title: 'Wstrzymane (${paused.length})',
            children: [for (final r in paused) row(r)],
          ),
        if (held.isNotEmpty)
          SectionCard(
            icon: Icons.lock_outline,
            title: 'Wstrzymane, bo sprawa zamknięta (${held.length})',
            line: 'Wrócą, gdy sprawa zostanie wznowiona.',
            children: [for (final r in held) row(r)],
          ),
        if (ended.isNotEmpty)
          SectionCard(
            icon: Icons.inventory_2_outlined,
            title: 'Zakończone i w archiwum (${ended.length})',
            children: [for (final r in ended) row(r)],
          ),
      ],
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({required this.routine, required this.index});

  final Routine routine;

  /// The row's place for the list keys (A29): Enter opens the routine.
  final int index;

  Future<void> _act(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(RoutinesRepository) call,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await call(ref.read(routinesRepositoryProvider));
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    }
    ref.invalidate(routinesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = routine;
    final today = formatRoutineDay(ref.read(routinesClockProvider)());
    final badge = endBadgePl(r);
    final muted = badge != null || r.status != RoutineStatus.active;
    final theme = Theme.of(context);
    void openIt({bool edit = false}) => pushDeskPage<void>(
      context,
      RoutinePageRequest(r.id, edit: edit),
      (_) => RoutineDetailScreen(routineId: r.id, edit: edit),
    );
    return KeyRow(
      index: index,
      id: 'routine-${r.id}',
      onOpen: openIt,
      onEdit: badge == null ? () => openIt(edit: true) : null,
      child: ListTile(
        key: Key('routine-row-${r.id}'),
        dense: true,
        title: Text(
          r.name,
          style: muted ? TextStyle(color: theme.colorScheme.outline) : null,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                describeRoutinePl(r, today: today),
                ?badge,
                if (badge == null && r.status == RoutineStatus.matterClosed)
                  matterClosedLabel,
              ].join(' · '),
            ),
            if (r.nature != null)
              NatureMark(
                subject: NatureSubject.commitment,
                id: r.id,
                nature: r.nature,
              ),
            if (r.moved case final m?) MovedLine(m),
          ],
        ),
        onTap: openIt,
        // A held one is brought back by its matter, not here.
        trailing: badge != null || r.status == RoutineStatus.matterClosed
            ? null
            : r.status == RoutineStatus.active
            ? IconButton(
                key: Key('routine-pause-${r.id}'),
                tooltip: 'Wstrzymaj',
                icon: const Icon(Icons.pause),
                onPressed: () =>
                    _act(context, ref, (repo) => repo.pauseRoutine(r.id)),
              )
            : IconButton(
                key: Key('routine-resume-${r.id}'),
                tooltip: 'Wznów',
                icon: const Icon(Icons.play_arrow),
                onPressed: () =>
                    _act(context, ref, (repo) => repo.activateRoutine(r.id)),
              ),
      ),
    );
  }
}
