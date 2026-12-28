import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/agenda/agenda_providers.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routines_screen.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/triage_actions.dart';

/// Agenda — the routines due today, the meetings, and what has been ticked off,
/// read from personal-agent (A3 D6). A9: done / skip on a routine, undo on a
/// tick, a triage's talk and postpone, and reading the calendars now.
class AgendaScreen extends ConsumerStatefulWidget {
  const AgendaScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends ConsumerState<AgendaScreen> {
  /// The reminders keep the agenda alive between visits, so without this the
  /// section came back with what it showed last: a task ticked or moved on
  /// Dziś, a triage already answered.
  @override
  void initState() {
    super.initState();
    if (ref.exists(agendaProvider)) {
      Future.microtask(() {
        if (mounted) ref.invalidate(agendaProvider);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final onOpenSettings = widget.onOpenSettings;
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final agenda = ref.watch(agendaProvider);
    // ⌘N a new routine, ⌘R read again (A24 D3).
    return ShortcutScope(
      newLabel: 'Nowa rutyna albo zadanie',
      onNew: () async {
        final container = ProviderScope.containerOf(context, listen: false);
        if (await openRoutineForm(context, ref) != null) {
          container.invalidate(agendaProvider);
        }
      },
      onRefresh: () {
        ref.invalidate(agendaProvider);
        ref.invalidate(openTriagesProvider);
      },
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Agenda',
          onRefresh: () {
            ref.invalidate(agendaProvider);
            ref.invalidate(openTriagesProvider);
          },
          busy: agenda.isLoading,
          actions: [
            TextButton.icon(
              key: const Key('agenda-new-routine'),
              onPressed: () async {
                if (await openRoutineForm(context, ref) != null) {
                  ref.invalidate(agendaProvider);
                }
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nowa'),
            ),
            TextButton.icon(
              key: const Key('agenda-routines'),
              onPressed: () async {
                await pushDeskPage<void>(
                  context,
                  const RoutinesPageRequest(),
                  (_) => const RoutinesScreen(),
                );
                ref.invalidate(agendaProvider);
              },
              icon: const Icon(Icons.list_alt, size: 18),
              label: const Text('Rutyny'),
            ),
            const _CalendarsButton(),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: agenda.when(
            // Read again after a word on a row, the page stays.
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(agendaProvider),
            ),
            data: (res) => _AgendaBody(res: res),
          ),
        ),
      ],
      ),
    );
  }
}

class _AgendaBody extends ConsumerWidget {
  const _AgendaBody({required this.res});

  final AgendaResponse res;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final triages = ref.watch(openTriagesProvider).valueOrNull ?? const {};
    final empty = res.routineItems.isEmpty &&
        res.calendarItems.isEmpty &&
        res.tickedItems.isEmpty;
    if (empty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_available_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Nic na dziś.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        if (res.calendarItems.isNotEmpty)
          SectionCard(
            icon: Icons.event_outlined,
            title: 'Spotkania',
            children: [
              for (final m in res.calendarItems)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.schedule),
                  title: Text(m.title),
                  subtitle: Text('${m.when(res.date)} · ${m.calendar}'),
                ),
            ],
          ),
        if (res.routineItems.isNotEmpty)
          SectionCard(
            icon: Icons.checklist_outlined,
            title: 'Do zrobienia',
            children: [
              for (final (i, r) in res.routineItems.indexed)
                // The list keys (A24 D4): Enter opens the routine, Space
                // marks it done with Cofnij; an open triage's buttons are the
                // row's own reactions, reached by Tab on the row (A28 D4).
                KeyRow(
                  index: i,
                  id: '${r.routineId}@${r.scheduledFor}',
                  onOpen: () => _openRoutine(context, ref, r.routineId),
                  onDone: () => _doneByKey(context, ref, r),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _RoutineTile(
                        item: r,
                        onOpen: () => _openRoutine(context, ref, r.routineId),
                      ),
                      if (triages[r.routineId] case final t?)
                        TriageButtons(
                          triage: t,
                          onChanged: () => ref.invalidate(agendaProvider),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        if (res.tickedItems.isNotEmpty)
          SectionCard(
            icon: Icons.done_all_outlined,
            title: 'Odhaczone',
            children: [
              // Rows of the list too (A28 D4): ↑ ↓ reach them, Enter opens
              // the routine, and Cofnij is only Tab's on the row under the
              // cursor, never a Tab away from anywhere (R2: ticks taken back
              // by a stray Tab and Space). Space does nothing here.
              for (final (i, t) in res.tickedItems.indexed)
                KeyRow(
                  index: res.routineItems.length + i,
                  id: 'ticked-${t.routineId}@${t.scheduledFor}',
                  onOpen: () => _openRoutine(context, ref, t.routineId),
                  child: _TickedTile(
                    item: t,
                    onOpen: () => _openRoutine(context, ref, t.routineId),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _openRoutine(
      BuildContext context, WidgetRef ref, String routineId) async {
    final container = ProviderScope.containerOf(context, listen: false);
    await pushDeskPage<void>(
      context,
      RoutinePageRequest(routineId),
      (_) => RoutineDetailScreen(routineId: routineId),
    );
    container.invalidate(agendaProvider);
  }
}

/// Why a tick was not stored, from PA's refusal where it has one (409
/// already ticked or not active, 422 nothing due that day, 404 no routine).
String refusalMessage(Object error, OccurrenceStatus status) {
  final e = error is AgendaException ? error : null;
  if (e?.code == 'routine_not_active') return 'Rutyna jest wstrzymana';
  return switch (e?.statusCode) {
    409 => 'Już odhaczone',
    422 => 'Nic nie przypada na ten dzień',
    404 => 'Nie ma takiej rutyny',
    _ => status == OccurrenceStatus.skipped
        ? 'Nie pominięto'
        : 'Nie odhaczono',
  };
}

/// Runs one agenda write and reads the agenda again; a failure is a snackbar.
Future<void> _write(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(AgendaRepository repo) call,
  String Function(Object e) failed,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await call(ref.read(agendaRepositoryProvider));
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(failed(e))));
  } finally {
    ref.invalidate(agendaProvider);
    ref.invalidate(openTriagesProvider);
  }
}

/// Space on a routine to do: done, as its check does, with Cofnij that takes
/// the tick back (A24 D4). A refusal is the check's own message.
Future<void> _doneByKey(
    BuildContext context, WidgetRef ref, AgendaRoutineItem item) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final repo = ref.read(agendaRepositoryProvider);
  final container = ProviderScope.containerOf(context, listen: false);
  void reread() {
    container.invalidate(agendaProvider);
    container.invalidate(openTriagesProvider);
  }

  try {
    await repo.resolveOccurrence(item.routineId, OccurrenceStatus.done,
        scheduledFor: item.isOneOff ? null : item.scheduledFor);
  } on Object catch (e) {
    messenger?.showSnackBar(
        SnackBar(content: Text(refusalMessage(e, OccurrenceStatus.done))));
    reread();
    return;
  }
  reread();
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('Zrobione: ${item.routineName}'),
      action: SnackBarAction(
        label: 'Cofnij',
        onPressed: () async {
          try {
            await repo.unresolveOccurrence(item.routineId,
                scheduledFor: item.scheduledFor);
          } on Object {
            messenger.showSnackBar(
                const SnackBar(content: Text('Nie cofnięto')));
          }
          reread();
        },
      ),
    ));
}

/// "Kalendarze": asks PA to read the calendars now (`POST /calendar/refresh`).
class _CalendarsButton extends ConsumerStatefulWidget {
  const _CalendarsButton();

  @override
  ConsumerState<_CalendarsButton> createState() => _CalendarsButtonState();
}

class _CalendarsButtonState extends ConsumerState<_CalendarsButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      key: const Key('agenda-calendars'),
      onPressed: _busy
          ? null
          : () async {
              setState(() => _busy = true);
              await _write(context, ref, (r) => r.refreshCalendars(),
                  (_) => 'Nie odświeżono kalendarzy');
              if (mounted) setState(() => _busy = false);
            },
      icon: _busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.sync, size: 18),
      label: const Text('Kalendarze'),
    );
  }
}

class _RoutineTile extends ConsumerWidget {
  const _RoutineTile({required this.item, required this.onOpen});

  final AgendaRoutineItem item;

  /// A click on the row opens the routine, as Enter does (Z3 D2).
  final VoidCallback onOpen;

  Future<void> _resolve(
      BuildContext context, WidgetRef ref, OccurrenceStatus status) {
    // A recurring routine on its day, a one-off on its due day (as the phone).
    return _write(
      context,
      ref,
      (r) => r.resolveOccurrence(item.routineId, status,
          scheduledFor: item.isOneOff ? null : item.scheduledFor),
      (e) => refusalMessage(e, status),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Read the agenda again after a page opened from the row is closed (the
    // container outlives the row, which may be rebuilt meanwhile).
    final container = ProviderScope.containerOf(context, listen: false);
    void reread() {
      container.invalidate(agendaProvider);
      container.invalidate(openTriagesProvider);
    }

    final matterId = item.matterId;
    return RowTap(
      onTap: onOpen,
      child: ListTile(
        dense: true,
        leading: Icon(
          Icons.radio_button_unchecked,
          color: lateColor(context, item.late),
        ),
        title: Text(item.routineName),
        subtitle: CommitmentSubtitle.maybe(
          note: item.late.isLate ? 'zaległe' : null,
          noteColor: lateColor(context, item.late),
          mark: item.nature == null
              ? null
              : NatureMark(
                  subject: NatureSubject.commitment,
                  id: item.routineId,
                  nature: item.nature,
                ),
          moved: item.moved,
          matter: matterId == null
              ? null
              : CommitmentMatterLink(
                  key: Key('agenda-matter-${item.routineId}'),
                  matterId: matterId,
                  matterTitle: item.matterTitle ?? '',
                  onClosed: reread,
                  taskId: item.routineId,
                ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.startTime?.isNotEmpty ?? false) Text(item.startTime!),
            IconButton(
              key: Key('agenda-done-${item.routineId}'),
              tooltip: 'Zrobione',
              icon: const Icon(Icons.check),
              onPressed: () => _resolve(context, ref, OccurrenceStatus.done),
            ),
            IconButton(
              key: Key('agenda-skip-${item.routineId}'),
              tooltip: 'Pomiń',
              icon: const Icon(Icons.redo),
              onPressed: () => _resolve(context, ref, OccurrenceStatus.skipped),
            ),
            TalkAboutButton(
              key: Key('agenda-talk-${item.routineId}'),
              name: item.routineName,
              matterId: matterId,
              matterTitle: item.matterTitle,
              onClosed: reread,
            ),
          ],
        ),
      ),
    );
  }
}

class _TickedTile extends ConsumerWidget {
  const _TickedTile({required this.item, required this.onOpen});

  final AgendaTickedItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    final skipped = item.status == OccurrenceStatus.skipped;
    return RowTap(
      onTap: onOpen,
      child: ListTile(
        dense: true,
        leading: Icon(skipped ? Icons.remove_circle_outline : Icons.check_circle,
            color: muted),
        title: Text(item.routineName, style: TextStyle(color: muted)),
        subtitle: skipped
            ? Text('pominięte', style: TextStyle(color: muted))
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.time != null) Text(item.time!, style: TextStyle(color: muted)),
            TextButton(
              key: Key('agenda-undo-${item.routineId}'),
              // The day is always sent: a recurring routine needs it, and PA
              // removes a one-off's one tick whatever the day (as the phone).
              onPressed: () => _write(
                context,
                ref,
                (r) => r.unresolveOccurrence(item.routineId,
                    scheduledFor: item.scheduledFor),
                (e) => e is AgendaException && e.code == 'not_resolved'
                    ? 'Nie ma czego cofnąć'
                    : 'Nie cofnięto',
              ),
              child: const Text('Cofnij'),
            ),
          ],
        ),
      ),
    );
  }
}
