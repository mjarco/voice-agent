import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';

import 'package:desk_agent/features/common/not_done.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/agenda/agenda_providers.dart';
import 'package:desk_agent/core/day_words.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routines_screen.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/common/triage_actions.dart';

/// Agenda — the routines due today, the meetings, and what has been ticked off,
/// read from personal-agent (A3 D6). A9: done / skip on a routine, undo on a
/// tick, a triage's talk and postpone, and reading the calendars now. Z4: any
/// other day, and a week of days.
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
        if (mounted) rereadAgenda(ref.invalidate);
      });
    }
  }

  /// The day shown, or a day of the week shown; null for today, whatever day
  /// that is by now.
  DateTime? _day;
  bool _week = false;

  /// The today of the last build, to notice midnight in a window left open.
  DateTime? _lastToday;

  DateTime get _today {
    final n = ref.read(agendaClockProvider)();
    return DateTime(n.year, n.month, n.day);
  }

  void _show(DateTime day, {bool? week}) => setState(() {
        _day = day == _today ? null : day;
        _week = week ?? _week;
      });

  void _step(int delta) =>
      _show(dayAfter(_day ?? _today, _week ? 7 * delta : delta));

  @override
  Widget build(BuildContext context) {
    final onOpenSettings = widget.onOpenSettings;
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final today = _today;
    // Over midnight: the day shown may have become today, and today's read is
    // still yesterday's.
    if (_day == today) _day = null;
    if (_lastToday != null && _lastToday != today) {
      Future.microtask(() {
        if (mounted) rereadAgenda(ref.invalidate);
      });
    }
    _lastToday = today;
    final day = _day ?? today;
    // Today is read as before (the reminders share that read); any other day
    // and a week come day by day.
    final span = _week
        ? (from: todayDate(mondayOf(day)), days: 7)
        : _day == null
            ? null
            : (from: todayDate(day), days: 1);
    final AsyncValue<Object> agenda = span == null
        ? ref.watch(agendaProvider)
        : ref.watch(agendaDaysProvider(span));
    // ⌘N a new routine, ⌘R read again (A24 D3).
    return ShortcutScope(
      newLabel: 'Nowa rutyna albo zadanie',
      onNew: () async {
        final container = ProviderScope.containerOf(context, listen: false);
        if (await openRoutineForm(context, ref) != null) {
          rereadAgenda(container.invalidate);
        }
      },
      onRefresh: () {
        rereadAgenda(ref.invalidate);
        ref.invalidate(openTriagesProvider);
      },
      onStep: _step,
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, box) {
          // With little room, or large letters, the quieter two are icons.
          final short = box.maxWidth <
              520 * MediaQuery.textScalerOf(context).scale(16) / 16;
          return SectionHeader(
          title: 'Agenda',
          onRefresh: () {
            rereadAgenda(ref.invalidate);
            ref.invalidate(openTriagesProvider);
          },
          busy: agenda.isLoading,
          actions: [
            FilledButton.icon(
              key: const Key('agenda-new-routine'),
              onPressed: () async {
                if (await openRoutineForm(context, ref) != null) {
                  rereadAgenda(ref.invalidate);
                }
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nowa'),
            ),
            _HeaderButton(
              key: const Key('agenda-routines'),
              short: short,
              onPressed: () async {
                await pushDeskPage<void>(
                  context,
                  const RoutinesPageRequest(),
                  (_) => const RoutinesScreen(),
                );
                rereadAgenda(ref.invalidate);
              },
              icon: const Icon(Icons.list_alt, size: 18),
              label: 'Rutyny',
            ),
            _CalendarsButton(short: short),
          ],
          );
        }),
        const Divider(height: 1),
        _DaysBar(
          day: day,
          today: today,
          week: _week,
          onStep: _step,
          onShow: _show,
        ),
        if (!_meetingsKnown(_week ? mondayOf(day) : day, today) ||
            (_week && !_meetingsKnown(dayAfter(mondayOf(day), 6), today)))
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              'Spotkania są znane od $_meetingsBack dni wstecz do '
              '$_meetingsAhead dni naprzód.',
              key: const Key('agenda-meetings-unknown'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ),
        Expanded(
          child: agenda.when(
            // Read again after a word on a row, the page stays.
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => rereadAgenda(ref.invalidate),
            ),
            data: (res) => switch (res) {
              AgendaDays(:final days) when _week => _WeekBody(
                  days: days,
                  today: today,
                  onOpenDay: (d) => _show(d, week: false),
                ),
              AgendaDays(:final days) when days.isNotEmpty =>
                _AgendaBody(res: days.first, isToday: false),
              AgendaResponse() => _AgendaBody(res: res),
              _ => const SizedBox.shrink(),
            },
          ),
        ),
      ],
      ),
    );
  }
}

/// A day in two columns (Z13): what is to be done on the left, the current
/// over the late; meetings and what was ticked off on the right.
class _AgendaBody extends ConsumerStatefulWidget {
  const _AgendaBody({required this.res, this.isToday = true});

  final AgendaResponse res;

  /// On another day a recurring routine cannot be ticked off: PA takes no
  /// tick before its day (Z4).
  final bool isToday;

  @override
  ConsumerState<_AgendaBody> createState() => _AgendaBodyState();
}

class _AgendaBodyState extends ConsumerState<_AgendaBody> {
  /// Moves the line of the present hour.
  late final Timer _minute;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _minute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final res = widget.res;
    final isToday = widget.isToday;
    final container = ProviderScope.containerOf(context, listen: false);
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
            Text(isToday ? 'Nic na dziś.' : 'Nic na ten dzień.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }

    // By the hour, those of no hour after them, as on Dziś; the late ones
    // under the current.
    final current = byHour([
      for (final r in res.routineItems)
        if (!r.late.isLate) r,
    ]);
    final late = [
      for (final r in res.routineItems)
        if (r.late.isLate) r,
    ];
    final now = ref.watch(agendaClockProvider)();
    final nowAt = isToday
        ? nowPlace([for (final r in current) minutesOf(r.startTime ?? '')], now)
        : null;
    Widget tile(int i, AgendaRoutineItem r) {
      void open() => _openRoutine(context, ref, r.routineId);
      // The list keys (A24 D4): Enter opens the routine, Space marks it done
      // with Cofnij; an open triage's buttons are the row's own reactions,
      // reached by Tab on the row (A28 D4).
      return Padding(
        // By what it is: the line of the present hour passing it does not
        // close what is open in it.
        key: ValueKey('row-${r.routineId}@${r.scheduledFor}'),
        padding: const EdgeInsets.only(bottom: 6),
        child: KeyRow(
          index: i,
          id: '${r.routineId}@${r.scheduledFor}',
          onOpen: open,
          onEdit: () => _openRoutine(context, ref, r.routineId, edit: true),
          onDone: _canTick(r, isToday)
              ? () => _doneByKey(context, ref, r)
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _RoutineTile(
                item: r,
                canTick: _canTick(r, isToday),
                onOpen: open,
              ),
              if (triages[r.routineId] case final t?)
                TriageButtons(
                  triage: t,
                  // Its window may outlive this day.
                  onChanged: () => rereadAgenda(container.invalidate),
                ),
            ],
          ),
        ),
      );
    }

    return SignalColumns(
      name: 'agenda',
      left: [
        SectionCard(
          icon: Icons.checklist_outlined,
          title: 'Do zrobienia',
          count: current.isEmpty ? null : current.length,
          line: current.isNotEmpty
              ? ''
              : late.isEmpty
              ? 'Nic do zrobienia.'
              : 'Nic nowego.',
          children: [
            const SizedBox(height: 8),
            for (final (i, r) in current.indexed) ...[
              if (i == nowAt) NowLine(now, key: const Key('agenda-now')),
              tile(i, r),
            ],
            if (nowAt == current.length)
              NowLine(now, key: const Key('agenda-now')),
            if (late.isNotEmpty) ...[
              LateHeading(late.length, late: gravest(late.map((r) => r.late))),
              for (final (i, r) in late.indexed) tile(current.length + i, r),
            ],
          ],
        ),
      ],
      right: [
        if (res.calendarItems.isNotEmpty)
          SectionCard(
            icon: Icons.event_outlined,
            title: 'Spotkania',
            count: res.calendarItems.length,
            children: [
              const SizedBox(height: 8),
              for (final m in res.calendarItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: SignalRow(
                    icon: Icons.schedule,
                    title: m.title,
                    subtitle: Text(m.calendar),
                    when: _meetingWhen(m, res.date),
                  ),
                ),
            ],
          ),
        if (res.tickedItems.isNotEmpty)
          SectionCard(
            icon: Icons.done_all_outlined,
            title: 'Odhaczone',
            count: res.tickedItems.length,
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
}

/// [items] by their hour, those of no hour last, else in PA's order.
List<AgendaRoutineItem> byHour(List<AgendaRoutineItem> items) {
  int place(AgendaRoutineItem r) => minutesOf(r.startTime ?? '') ?? 24 * 60;
  final sorted = items.indexed.toList()
    ..sort((a, b) {
      final by = place(a.$2).compareTo(place(b.$2));
      return by != 0 ? by : a.$1.compareTo(b.$1);
    });
  return [for (final (_, r) in sorted) r];
}

/// "od 29.12" of a late one; its hour of another.
String _when(AgendaRoutineItem r) {
  final day = r.late.isLate ? DateTime.tryParse(r.scheduledFor) : null;
  return day == null ? r.startTime ?? '' : 'od ${dayLabel(day)}';
}

String _meetingWhen(AgendaCalendarItem m, String day) =>
    m.when(day).replaceFirst(RegExp(r'^all day$'), 'cały dzień');

/// How far personal-agent's calendar mirror goes (its ADR-API-101 and
/// ADR-API-162): a day beyond says so, not that it has no meetings.
const _meetingsBack = 7;
const _meetingsAhead = 60;

bool _meetingsKnown(DateTime day, DateTime today) =>
    !day.isBefore(dayAfter(today, -_meetingsBack)) &&
    !day.isAfter(dayAfter(today, _meetingsAhead));

/// Whether [item], shown on today's or another day's agenda, can be done now:
/// a one-off early too, a recurring one only once its day has come.
bool _canTick(AgendaRoutineItem item, bool isToday) => isToday || item.isOneOff;

Future<void> _openRoutine(
    BuildContext context, WidgetRef ref, String routineId,
    {bool edit = false}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await pushDeskPage<void>(
    context,
    RoutinePageRequest(routineId, edit: edit),
    (_) => RoutineDetailScreen(routineId: routineId, edit: edit),
  );
  rereadAgenda(container.invalidate);
}

/// Which day or week is shown, and the ways to another (Z4): ‹ ›, the date
/// (a calendar to pick from), "Dziś", and a day or a week.
class _DaysBar extends StatelessWidget {
  const _DaysBar({
    required this.day,
    required this.today,
    required this.week,
    required this.onStep,
    required this.onShow,
  });

  final DateTime day;
  final DateTime today;
  final bool week;
  final void Function(int delta) onStep;
  final void Function(DateTime day, {bool? week}) onShow;

  @override
  Widget build(BuildContext context) {
    final monday = mondayOf(day);
    final onToday = week ? monday == mondayOf(today) : day == today;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          IconButton(
            key: const Key('agenda-earlier'),
            tooltip: week ? 'Tydzień wcześniej (←)' : 'Dzień wcześniej (←)',
            onPressed: () => onStep(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            key: const Key('agenda-later'),
            tooltip: week ? 'Tydzień później (→)' : 'Dzień później (→)',
            onPressed: () => onStep(1),
            icon: const Icon(Icons.chevron_right),
          ),
          // The rest of the width, so the switch keeps its place at the right
          // whatever the date is.
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: TextButton.icon(
                    key: const Key('agenda-date'),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: DateTime(2015),
                        lastDate: DateTime(today.year + 5, 12, 31),
                      );
                      if (picked != null && context.mounted) onShow(picked);
                    },
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(
                      week ? weekTitle(monday) : capitalised(dayTitle(day, today)),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (!onToday)
                  TextButton(
                    key: const Key('agenda-today'),
                    onPressed: () => onShow(today),
                    child: const Text('Dziś'),
                  ),
              ],
            ),
          ),
          SegmentedButton<bool>(
            key: const Key('agenda-span'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Dzień')),
              ButtonSegment(value: true, label: Text('Tydzień')),
            ],
            selected: {week},
            onSelectionChanged: (v) => onShow(day, week: v.single),
          ),
        ],
      ),
    );
  }
}

/// Seven days beside each other, Monday first (Z4, Z13); in a narrow window
/// under each other. A day's name opens the day, a commitment its page; the
/// routines of every day are one line over the days, so they do not bury the
/// rest. Only what can be done now answers Space.
class _WeekBody extends ConsumerWidget {
  const _WeekBody({
    required this.days,
    required this.today,
    required this.onOpenDay,
  });

  final List<AgendaResponse> days;
  final DateTime today;
  final void Function(DateTime day) onOpenDay;

  static const _short = ['pon.', 'wt.', 'śr.', 'czw.', 'pt.', 'sob.', 'niedz.'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    bool daily(AgendaRoutineItem r) => r.everyDay && !r.late.isLate;
    final everyDay = {
      for (final d in days)
        for (final r in d.routineItems)
          if (daily(r)) r.routineName,
    };
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= SignalColumns.twoFrom;
        var index = 0;
        final cards = <Widget>[];
        for (final res in days) {
          final date = DateTime.parse(res.date);
          final isToday = date == today;
          final current = byHour([
            for (final r in res.routineItems)
              if (!daily(r) && !r.late.isLate) r,
          ]);
          final late = [
            for (final r in res.routineItems)
              if (r.late.isLate) r,
          ];
          final done = res.tickedItems
              .where((t) => t.status != OccurrenceStatus.skipped)
              .length;
          final skipped = res.tickedItems.length - done;
          void openDay() => onOpenDay(date);
          Widget line(String text, {Color? color}) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color ?? muted),
            ),
          );
          Widget cell(AgendaRoutineItem r) => KeyRow(
            index: index++,
            id: '${res.date}-${r.routineId}@${r.scheduledFor}',
            onOpen: () => _openRoutine(context, ref, r.routineId),
            onEdit: () => _openRoutine(context, ref, r.routineId, edit: true),
            onDone: _canTick(r, isToday)
                ? () => _doneByKey(context, ref, r)
                : null,
            child: _WeekCell(
              title: r.routineName,
              color: kindColor(context, r.nature?.kind ?? ''),
              when: _when(r),
              late: r.late,
              line: [
                ?stepsLine(r.steps),
                if ((r.matterTitle ?? '').isNotEmpty) r.matterTitle!,
              ].join(' · '),
              onTap: () => _openRoutine(context, ref, r.routineId),
            ),
          );
          cards.add(
            Card(
              key: Key('agenda-week-${res.date}'),
              margin: wide ? EdgeInsets.zero : const EdgeInsets.only(bottom: 12),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: isToday
                    ? BorderSide(color: theme.colorScheme.primary, width: 2)
                    : BorderSide.none,
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    KeyRow(
                      index: index++,
                      id: 'day-${res.date}',
                      onOpen: openDay,
                      child: RowTap(
                        key: Key('agenda-day-${res.date}'),
                        onTap: openDay,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Text(
                            wide
                                ? '${_short[date.weekday - 1]} ${date.day}'
                                : capitalised(dayTitle(date, today)),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: isToday
                                  ? theme.colorScheme.primary
                                  : date.isBefore(today)
                                  ? muted
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (done > 0)
                      line('✓ $done zrobione', color: movedColor(context)),
                    if (skipped > 0) line('$skipped pominięte'),
                    if (late.isNotEmpty)
                      line(
                        '! ${late.length} zaległe',
                        color: lateColor(
                          context,
                          gravest(late.map((r) => r.late)),
                        ),
                      ),
                    for (final m in res.calendarItems)
                      _WeekCell(
                        title: m.title,
                        color: theme.colorScheme.outline,
                        when: _meetingWhen(m, res.date),
                        line: m.calendar,
                      ),
                    for (final r in current) cell(r),
                    for (final r in late) cell(r),
                    if (res.routineItems.every(daily) &&
                        res.calendarItems.isEmpty &&
                        res.tickedItems.isEmpty)
                      line('Nic.'),
                  ],
                ),
              ),
            ),
          );
        }
        final head = everyDay.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Codziennie: ${everyDay.join(', ')}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              if (wide)
                ConstrainedBox(
                  // The days reach the bottom of the window.
                  constraints: BoxConstraints(
                    minHeight: (box.maxHeight - (everyDay.isEmpty ? 40 : 72))
                        .clamp(0, double.infinity),
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, c) in cards.indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(child: c),
                        ],
                      ],
                    ),
                  ),
                )
              else
                ...cards,
            ],
          ),
        );
      },
    );
  }
}

/// A task or a meeting in a day of the week: small, its kind's colour on the
/// edge.
class _WeekCell extends StatelessWidget {
  const _WeekCell({
    required this.title,
    required this.color,
    this.when = '',
    this.line = '',
    this.late = Lateness.none,
    this.onTap,
  });

  final String title;
  final Color color;
  final String when;
  final String line;
  final Lateness late;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: color.withValues(alpha: 0.08),
        borderRadius: const BorderRadius.horizontal(
          left: Radius.circular(4),
          right: Radius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: RowTap(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (when.isNotEmpty)
                  Text(
                    when,
                    style: small?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: lateColor(context, late),
                    ),
                  ),
                Text(title, style: theme.textTheme.bodyMedium),
                if (line.isNotEmpty)
                  Text(
                    line,
                    style: small?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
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
  // The container outlives the row, which another day may replace meanwhile.
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await call(container.read(agendaRepositoryProvider));
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(failed(e))));
  } finally {
    rereadAgenda(container.invalidate);
    container.invalidate(openTriagesProvider);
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
    rereadAgenda(container.invalidate);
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
/// A button of the header; only its icon when [short].
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    super.key,
    required this.short,
    required this.onPressed,
    required this.icon,
    required this.label,
  });

  final bool short;
  final VoidCallback? onPressed;
  final Widget icon;
  final String label;

  @override
  Widget build(BuildContext context) => short
      ? IconButton(tooltip: label, onPressed: onPressed, icon: icon)
      : TextButton.icon(
          onPressed: onPressed,
          icon: icon,
          label: Text(label),
        );
}

class _CalendarsButton extends ConsumerStatefulWidget {
  const _CalendarsButton({required this.short});

  final bool short;

  @override
  ConsumerState<_CalendarsButton> createState() => _CalendarsButtonState();
}

class _CalendarsButtonState extends ConsumerState<_CalendarsButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return _HeaderButton(
      key: const Key('agenda-calendars'),
      short: widget.short,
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
      label: 'Kalendarze',
    );
  }
}

class _RoutineTile extends ConsumerWidget {
  const _RoutineTile({
    required this.item,
    required this.canTick,
    required this.onOpen,
  });

  final AgendaRoutineItem item;

  /// Off for a recurring routine of a day ahead (Z4).
  final bool canTick;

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
      rereadAgenda(container.invalidate);
      container.invalidate(openTriagesProvider);
    }

    final matterId = item.matterId;
    final done = item.steps.where((s) => s.done).length;
    return SignalRow(
      title: item.routineName,
      kind: item.nature?.kind ?? '',
      onTap: onOpen,
      when: _when(item),
      late: item.late,
      steps: stepsLine(item.steps) == null
          ? null
          : (done: done, total: item.steps.length),
      subtitle: CommitmentSubtitle.maybe(
        // Its hour gave way to the day it is late from.
        note: item.late.isLate ? item.startTime : null,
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
      actions: [
        if (canTick) ...[
          IconButton(
            key: Key('agenda-done-${item.routineId}'),
            tooltip: 'Zrobione',
            icon: const Icon(Icons.check),
            onPressed: () => _resolve(context, ref, OccurrenceStatus.done),
          ),
          // An open triage has its own answers under the row.
          if (!item.isTriage)
            NotDoneButton(
              key: Key('agenda-skip-${item.routineId}'),
              routineId: item.routineId,
              name: item.routineName,
              kind: item.kind,
              scheduledFor: item.scheduledFor,
              onStored: reread,
            ),
        ],
        TalkAboutButton(
          key: Key('agenda-talk-${item.routineId}'),
          name: item.routineName,
          matterId: matterId,
          matterTitle: item.matterTitle,
          onClosed: reread,
        ),
      ],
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: Icon(
          skipped ? Icons.remove_circle_outline : Icons.check,
          color: skipped ? muted : movedColor(context),
        ),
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
