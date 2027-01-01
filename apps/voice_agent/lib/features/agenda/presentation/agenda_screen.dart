import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:voice_agent/core/widgets/nature.dart';
import 'package:voice_agent/core/widgets/not_done.dart';
import 'package:voice_agent/core/widgets/step_ticks.dart';
import 'package:voice_agent/core/widgets/progress.dart';
import 'package:voice_agent/core/providers/open_triages_provider.dart';
import 'package:voice_agent/core/widgets/triage_actions.dart';
import 'package:voice_agent/core/providers/routine_changes_provider.dart';
import 'package:voice_agent/core/theme/app_colors.dart';
import 'package:voice_agent/core/widgets/app_bar_actions.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:pa_core/features/agenda/domain/agenda_state.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_notifier.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_providers.dart';

class AgendaScreen extends ConsumerStatefulWidget {
  const AgendaScreen({super.key, this.footer});

  /// Shown below the day, on every day: the router puts the routines' section
  /// here (ADR-ARCH-012), so this feature does not import another.
  final Widget? footer;

  @override
  ConsumerState<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends ConsumerState<AgendaScreen> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(agendaNotifierProvider);
    final notifier = ref.read(agendaNotifierProvider.notifier);
    ref.listen<int>(routinesEditedProvider, (_, _) => notifier.refresh());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Agenda'),
        actions: const [AppBarActions()],
      ),
      body: Column(
        children: [
          _DateNavigationBar(
            date: notifier.selectedDate,
            isToday: notifier.isToday,
            onPrevious: notifier.canGoBack ? notifier.previousDay : null,
            onNext: notifier.nextDay,
            onToday: notifier.goToToday,
            onSelect: notifier.selectDate,
          ),
          Expanded(child: _buildBody(state, notifier)),
        ],
      ),
    );
  }

  /// The footer keeps its place and its state across days and reloads: a key
  /// of its own, so a different count of rows above does not rebuild it.
  Widget? get _footer => widget.footer == null
      ? null
      : KeyedSubtree(
          key: const ValueKey('agenda-footer'),
          child: widget.footer!,
        );

  /// A day still loading or failed with nothing cached shows its state above
  /// the footer: the routines read their own endpoint and may still answer.
  Widget _withFooter(Widget top) {
    final footer = _footer;
    if (footer == null) return top;
    return ListView(
      children: [
        Padding(padding: const EdgeInsets.symmetric(vertical: 48), child: top),
        footer,
      ],
    );
  }

  Widget _buildBody(AgendaState state, AgendaNotifier notifier) {
    return switch (state) {
      AgendaInitial() => _withFooter(
        const Center(child: CircularProgressIndicator()),
      ),
      AgendaLoading(cached: final cached) =>
        cached != null
            ? _buildContent(
                cached.response,
                notifier,
                staleAt: cached.fetchedAt,
                isRefreshing: true,
              )
            : _withFooter(const Center(child: CircularProgressIndicator())),
      AgendaLoaded(response: final response, fetchedAt: final fetchedAt) =>
        _buildContent(response, notifier, staleAt: fetchedAt),
      AgendaError(message: final message, cached: final cached) =>
        cached != null
            ? _buildContent(
                cached.response,
                notifier,
                staleAt: cached.fetchedAt,
                errorMessage: message,
              )
            : _withFooter(_buildError(message, notifier)),
    };
  }

  Widget _buildContent(
    AgendaResponse response,
    AgendaNotifier notifier, {
    DateTime? staleAt,
    bool isRefreshing = false,
    String? errorMessage,
  }) {
    final routineItems = response.routineItems;
    final triages = ref.watch(openTriagesProvider).valueOrNull ?? const {};
    final meetings = response.calendarItems;
    final ticked = response.tickedItems;
    final isEmpty = routineItems.isEmpty && meetings.isEmpty && ticked.isEmpty;

    return Column(
      children: [
        if (errorMessage != null)
          MaterialBanner(
            content: Text(errorMessage),
            actions: [
              TextButton(
                onPressed: notifier.refresh,
                child: const Text('Retry'),
              ),
            ],
          ),
        if (isRefreshing) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.read(agendaTickedProvider.notifier).state++;
              await notifier.refreshWithCalendars();
            },
            child: isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 120),
                      Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 64,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                            SizedBox(height: 16),
                            Text(
                              'No items for this date',
                              style: TextStyle(
                                fontSize: 16,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ?_footer,
                    ],
                  )
                : ListView(
                    children: [
                      if (meetings.isNotEmpty) ...[
                        _SectionHeader(
                          title: 'Meetings',
                          count: meetings.length,
                        ),
                        GlassList(
                          children: [
                            for (final m in meetings)
                              _MeetingTile(meeting: m, day: response.date),
                          ],
                        ),
                      ],
                      if (routineItems.isNotEmpty) ...[
                        _SectionHeader(
                          title: 'To do',
                          count: routineItems.length,
                        ),
                        // The server's order: overdue first, then by day,
                        // hour and name.
                        GlassList(
                          children: [
                            for (final item in routineItems)
                              _RoutineItemTile(
                                item: item,
                                ahead: !notifier.isToday,
                                triage: triages[item.routineId],
                                onComplete: () =>
                                    _handleResolve(item, OccurrenceStatus.done),
                                onEdit: () => _handleEdit(item),
                              ),
                          ],
                        ),
                      ],
                      if (ticked.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        // Folded: what was ticked on the day, newest first,
                        // each with its Undo.
                        GlassList(
                          children: [
                            ExpansionTile(
                              key: const Key('agenda-ticked-section'),
                              title: Text(
                                '${notifier.isToday ? 'Done today' : 'Done that day'} (${ticked.length})',
                              ),
                              children: ticked
                                  .map(
                                    (t) => _TickedTile(
                                      item: t,
                                      day: response.date,
                                      onUndo: () => _handleUndoTicked(t),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ],
                      ?_footer,
                      // Room for the floating tab bar.
                      const SizedBox(height: 96),
                    ],
                  ),
          ),
        ),
        if (staleAt != null && !_isRecent(staleAt))
          _StaleDataBanner(fetchedAt: staleAt),
      ],
    );
  }

  bool _isRecent(DateTime fetchedAt) =>
      DateTime.now().difference(fetchedAt).inMinutes < 5;

  Widget _buildError(String message, AgendaNotifier notifier) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.error_outline,
            size: 64,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: notifier.refresh,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  /// Ticks the row off; a ticked row leaves the agenda, so the snackbar
  /// offers to undo it.
  Future<void> _handleResolve(
    AgendaRoutineItem item,
    OccurrenceStatus status,
  ) async {
    final notifier = ref.read(agendaNotifierProvider.notifier);
    final refusal = await notifier.resolveOccurrence(item, status);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (refusal != null) {
      messenger.showSnackBar(SnackBar(content: Text(refusal)));
      return;
    }
    ref.read(agendaTickedProvider.notifier).state++;
    final verb = status == OccurrenceStatus.skipped ? 'Skipped' : 'Done';
    // The newest tick's Undo shows at once, not behind an older one.
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        key: Key('agenda-ticked-${item.routineId}'),
        content: Text('$verb: ${item.routineName}'),
        // A snackbar with an action stays until dismissed unless told
        // otherwise; the Undo must run out by itself.
        persist: false,
        action: SnackBarAction(
          key: Key('agenda-undo-${item.routineId}'),
          label: 'Undo',
          onPressed: () => _handleUndo(item),
        ),
      ),
    );
  }

  /// Opens the routine's form, the same one as its page in the Agenda; a
  /// saved edit changes the row, so the day is read again and the routines'
  /// section is told.
  Future<void> _handleEdit(AgendaRoutineItem item) async {
    final saved = await context.push<Routine>(
      '/agenda/routines/${item.routineId}/edit',
    );
    if (!mounted || saved == null) return;
    ref.read(agendaNotifierProvider.notifier).refresh();
    ref.read(agendaTickedProvider.notifier).state++;
  }

  Future<void> _handleUndoTicked(AgendaTickedItem item) async {
    final notifier = ref.read(agendaNotifierProvider.notifier);
    final refusal = await notifier.undoTicked(item);
    if (refusal == null && mounted) {
      ref.read(agendaTickedProvider.notifier).state++;
    }
    if (refusal != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(refusal)));
    }
  }

  Future<void> _handleUndo(AgendaRoutineItem item) async {
    final notifier = ref.read(agendaNotifierProvider.notifier);
    final refusal = await notifier.undoOccurrence(item);
    if (refusal == null && mounted) {
      ref.read(agendaTickedProvider.notifier).state++;
    }
    if (refusal != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(refusal)));
    }
  }
}

class _DateNavigationBar extends StatelessWidget {
  const _DateNavigationBar({
    required this.date,
    required this.isToday,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
    required this.onSelect,
  });

  final DateTime date;
  final bool isToday;

  /// Null on today: past days are not shown.
  final VoidCallback? onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;
  final void Function(DateTime day) onSelect;

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  String _formatDate(DateTime d) =>
      '${_weekdays[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}, ${d.year}';

  @override
  Widget build(BuildContext context) {
    final formatted = _formatDate(date);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        children: [
          Row(
            children: [
              // Round glass buttons, as the mockups' agenda (off-roadmap S3).
              GlassIconButton(
                key: const Key('agenda-prev-day'),
                icon: Icons.chevron_left,
                tooltip: 'Previous day',
                onPressed: onPrevious,
              ),
              Expanded(
                child: Text(
                  formatted,
                  key: const Key('agenda-date-label'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!isToday) ...[
                ActionChip(
                  key: const Key('agenda-today-btn'),
                  label: const Text('Today'),
                  onPressed: onToday,
                ),
                const SizedBox(width: 6),
              ],
              GlassIconButton(
                key: const Key('agenda-next-day'),
                icon: Icons.chevron_right,
                tooltip: 'Next day',
                onPressed: onNext,
              ),
            ],
          ),
          const SizedBox(height: 10),
          _WeekStrip(selected: date, onSelect: onSelect),
        ],
      ),
    );
  }
}

/// Seven days as pills, the chosen one solid: from today while the chosen
/// day is in this week, else around it. Past days are not shown.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.selected, required this.onSelect});

  final DateTime selected;
  final void Function(DateTime day) onSelect;

  static const _short = ['pn', 'wt', 'śr', 'cz', 'pt', 'sb', 'nd'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final chosen = DateTime(selected.year, selected.month, selected.day);
    final offset = chosen.difference(today).inDays;
    final first = offset < 7 ? today : chosen.subtract(const Duration(days: 3));
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Builder(
              builder: (context) {
                final day = DateTime(first.year, first.month, first.day + i);
                final on = day == chosen;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Material(
                    key: Key('agenda-week-${day.day}'),
                    color: on ? scheme.onSurface : colors.chip,
                    shape: StadiumBorder(
                      side: BorderSide(color: colors.glassLine),
                    ),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => onSelect(day),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            Text(
                              _short[day.weekday - 1],
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: on
                                    ? scheme.surface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              '${day.day}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: on ? scheme.surface : scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.count});
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 16, 8),
      child: Row(
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 8),
          GlassPill('$count', minWidth: 28),
        ],
      ),
    );
  }
}

/// A meeting is shown, never ticked off: no checkbox, no actions.
class _MeetingTile extends StatelessWidget {
  const _MeetingTile({required this.meeting, required this.day});
  final AgendaCalendarItem meeting;
  final String day;

  @override
  Widget build(BuildContext context) {
    return GlassRow(
      key: Key('meeting-${meeting.calendar}-${meeting.uid}-${meeting.start}'),
      leading: const Icon(Icons.event_outlined, size: 20),
      title: meeting.title,
      subtitle: meeting.when(day),
      trailing: _StatusBadge(label: meeting.calendar),
    );
  }
}

/// A routine due: a recurring one's day or a one-off task in its window.
/// Swiping asks a one-off for another day and skips the day of a repeating
/// one; the expanded row ticks its steps, ticks it off and opens its form.
/// A task's subtitle with what moved lately under it.
class _WithMoved extends StatelessWidget {
  const _WithMoved({required this.moved, required this.child});
  final Moved? moved;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final m = moved;
    if (m == null) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [child, MovedLine(m)],
    );
  }
}

class _RoutineItemTile extends ConsumerWidget {
  const _RoutineItemTile({
    required this.item,
    required this.onComplete,
    required this.onEdit,
    this.ahead = false,
    this.triage,
  });
  final AgendaRoutineItem item;

  /// On a day to come: a repeating one cannot be done before its day
  /// (personal-agent refuses it), a one-off can.
  final bool ahead;
  bool get _canTick => !ahead || item.isOneOff;

  /// The triage this task is the commitment of (ADR-CORE-138 of
  /// personal-agent): Skip becomes "Przełóż", and "Porozmawiaj" opens its talk.
  final Triage? triage;
  final VoidCallback onComplete;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = item.dueWindow;
    final triage = this.triage;
    final word = notDoneWord(item.kind, day: item.scheduledFor);
    Future<void> ask() => askNotDone(
      context,
      id: item.routineId,
      name: item.routineName,
      kind: item.kind,
      day: item.scheduledFor,
    );
    return Dismissible(
      key: Key('routine-dismiss-${item.routineId}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: AppColors.of(context).warning,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        child: Text(
          triage == null ? word : 'Przełóż',
          style: TextStyle(color: AppColors.of(context).onWarning),
        ),
      ),
      confirmDismiss: (_) async {
        if (triage != null) {
          await postponeTriage(context, ref, triage);
        } else if (item.isTriage) {
          // Its triage is not read yet; a day of its own is not for a swipe.
        } else if (item.isOneOff) {
          await ask();
        } else {
          await skipDay(
            context,
            id: item.routineId,
            name: item.routineName,
            day: item.scheduledFor,
          );
        }
        return false;
      },
      child: ExpansionTile(
        key: Key('routine-item-${item.routineId}'),
        leading: triage != null
            ? const Icon(Icons.psychology_alt_outlined)
            : item.late.isLate
            ? Icon(Icons.warning, color: lateColor(context, item.late))
            : Icon(
                item.isOneOff ? Icons.task_alt : Icons.repeat,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        title: Text(item.routineName),
        subtitle: _WithMoved(
          moved: item.moved,
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (item.startTime != null) Text(item.startTime!),
              _StatusBadge(
                label: triage != null
                    ? 'triaż'
                    : item.isOneOff
                    ? 'task'
                    : 'routine',
              ),
              if (triage != null) Text(triage.why(DateTime.now())),
              if (triage != null && triage.question.isNotEmpty)
                Text(triage.question),
              if (triage == null)
                NatureMark(
                  subject: NatureSubject.commitment,
                  id: item.routineId,
                  title: item.routineName,
                  nature: item.nature,
                ),
              if (stepsLine(item.steps) case final line?) Text(line),
              if (item.isOneOff && window != null)
                Text(
                  window.describeFrom(item.scheduledFor),
                  key: Key('routine-window-${item.routineId}'),
                )
              else if (item.late.isLate)
                Text(
                  'since ${item.scheduledFor}',
                  key: Key('routine-since-${item.routineId}'),
                ),
            ],
          ),
        ),
        children: [
          if (item.steps.isNotEmpty)
            StepTicks(
              commitmentId: item.routineId,
              steps: item.steps,
              canTick: _canTick,
              day: item.isOneOff ? null : item.scheduledFor,
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              children: [
                if (triage != null) ...[
                  FilledButton.icon(
                    key: Key('triage-talk-${triage.id}'),
                    onPressed: () => openTriageTalk(context, ref, triage),
                    icon: const Icon(Icons.forum_outlined),
                    label: const Text('Porozmawiaj'),
                  ),
                  if (ref.watch(progressKnownProvider).valueOrNull ?? true)
                    OutlinedButton.icon(
                    key: Key('triage-moved-${triage.id}'),
                    onPressed: () => triageMoved(context, ref, triage),
                    icon: const Icon(Icons.trending_up),
                    label: const Text('To się ruszyło'),
                  ),
                  if (triage.canLetGo)
                    OutlinedButton.icon(
                      key: Key('triage-let-go-${triage.id}'),
                      onPressed: () => letTriageGo(context, ref, triage),
                      icon: const Icon(Icons.air),
                      label: const Text('Odpuszczam'),
                    ),
                  OutlinedButton.icon(
                    key: Key('triage-postpone-${triage.id}'),
                    onPressed: () => postponeTriage(context, ref, triage),
                    icon: const Icon(Icons.schedule),
                    label: const Text('Przełóż'),
                  ),
                ],
                ElevatedButton.icon(
                  key: Key('routine-complete-${item.routineId}'),
                  onPressed: _canTick ? onComplete : null,
                  icon: const Icon(Icons.check),
                  label: const Text('Done'),
                ),
                // PA's own triage is put off as a triage, not as a task.
                if (triage == null && !item.isTriage)
                  OutlinedButton.icon(
                    key: Key('routine-skip-${item.routineId}'),
                    onPressed: ask,
                    icon: Icon(notDoneIcon(item.kind)),
                    label: Text(word),
                  ),
                OutlinedButton.icon(
                  key: Key('routine-edit-${item.routineId}'),
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit),
                  label: const Text('Edit'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A tick of the day: done or skipped, at what hour, for which day when it
/// was not this one, with Undo.
class _TickedTile extends StatelessWidget {
  const _TickedTile({
    required this.item,
    required this.day,
    required this.onUndo,
  });
  final AgendaTickedItem item;
  final String day;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final skipped = item.status == OccurrenceStatus.skipped;
    final time = item.time;
    return ListTile(
      key: Key('ticked-${item.routineId}-${item.scheduledFor}'),
      leading: Icon(
        skipped ? Icons.skip_next : Icons.check,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(item.routineName),
      subtitle: Text(
        [
          skipped ? 'skipped' : 'done',
          ?time,
          if (item.scheduledFor != day) 'for ${item.scheduledFor}',
        ].join(' · '),
      ),
      trailing: TextButton(
        key: Key('ticked-undo-${item.routineId}-${item.scheduledFor}'),
        onPressed: onUndo,
        child: const Text('Undo'),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.of(context).chip,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _StaleDataBanner extends StatelessWidget {
  const _StaleDataBanner({required this.fetchedAt});
  final DateTime fetchedAt;

  @override
  Widget build(BuildContext context) {
    final formatted =
        '${fetchedAt.hour.toString().padLeft(2, '0')}:${fetchedAt.minute.toString().padLeft(2, '0')}';
    return Container(
      key: const Key('stale-data-banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 16),
      color: AppColors.of(context).chip,
      child: Text(
        'Last updated at $formatted',
        style: Theme.of(context).textTheme.bodySmall,
        textAlign: TextAlign.center,
      ),
    );
  }
}
