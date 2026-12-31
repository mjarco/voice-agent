import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/day_story.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/routine.dart' show RoutineKind;
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/core/models/triage.dart';

import 'package:desk_agent/features/common/not_done.dart';
import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/today/opened_card.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/common/triage_actions.dart';
import 'package:desk_agent/features/today/today_providers.dart';

/// Dziś — the owner's day as personal-agent composes it (A3 D2), with its
/// actions (A9): a task's done / skip (undo in the snackbar) as the view
/// carries them, a
/// triage's talk and postpone, and the evening's words to settle.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final today = ref.watch(todayProvider);
    void refresh() {
      ref.invalidate(todayProvider);
      ref.invalidate(openTriagesProvider);
      ref.invalidate(eveningPendingProvider);
    }

    // ⌘R read again (A24 D3). Dziś has nothing of its own to add: ⌘N and
    // ⌘L do nothing here.
    return ShortcutScope(
      onRefresh: refresh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Dziś',
            line: today.valueOrNull?.title ?? '',
            onRefresh: refresh,
            busy: today.isLoading,
          ),
          const Divider(height: 1),
          Expanded(
            child: today.when(
              // Read again after a word on a row, the page stays.
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => SectionError(
                message: '$e',
                onRetry: () => ref.invalidate(todayProvider),
              ),
              data: (view) => _TodayBody(view: view),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dziś in two columns (Z13): the day's rows on the left, the current ones
/// over the late ones; food, what waits, what is under way, shopping and, folded,
/// the way back to recent things on the right. In a narrow window one under
/// the other.
class _TodayBody extends ConsumerWidget {
  const _TodayBody({required this.view});

  final TodayView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final triages = ref.watch(openTriagesProvider).valueOrNull ?? const {};
    final pending =
        ref.watch(eveningPendingProvider).valueOrNull ??
        const <PendingUtterance>[];
    final pinned = view.matters.pinned;
    final day = splitDay(view.agenda.items);
    final step = view.nextStep;
    final waiting = [for (final m in view.matters.items) if (m.waiting) m];
    final underWay = [for (final m in view.matters.items) if (!m.waiting) m];
    final moved = ref.watch(recentlyMovedProvider).valueOrNull?.length ?? 0;
    final opened = ref.watch(recentlyOpenedProvider).valueOrNull?.length ?? 0;
    final recentOpen = ref.watch(foldOpenProvider(_recentFold));
    // One sequence for the list keys, in the order the blocks stand (A28
    // D5): the left column whole, then the right one. A row's buttons are
    // its reactions, reached by Tab on the row under the cursor (D4); an open
    // triage's two buttons belong to its commitment's row.
    final agendaStart = pinned.length;
    final stepIndex = agendaStart + view.agenda.items.length;
    final pendingStart = stepIndex + (step == null ? 0 : 1);
    final foodIndex = pendingStart + pending.length;
    final waitingStart = foodIndex + 1;
    final underWayStart = waitingStart + waiting.length;
    final shoppingIndex = underWayStart + underWay.length;
    final recentIndex = shoppingIndex + 1;
    final movedStart = recentIndex + 1;
    // After every row the card of what moved can have.
    final openedStart = movedStart + moved + 1;
    void openMatter(String id) {
      final container = ProviderScope.containerOf(context, listen: false);
      requestPage(
        ref,
        MatterPageRequest(
          id,
          onClosed: () => container.invalidate(todayProvider),
        ),
      );
    }

    final left = <Widget>[
      // First on the page, whatever their activity, each with its line of
      // state; Enter opens the matter (its history and its chat).
      if (pinned.isNotEmpty)
        SectionCard(
          icon: Icons.push_pin_outlined,
          title: 'Przypięte',
          children: [
            for (final (i, m) in pinned.indexed)
              KeyRow(
                index: i,
                id: 'pinned-${m.id}',
                onOpen: () => openMatter(m.id),
                child: ListTile(
                  dense: true,
                  title: Text(m.title),
                  subtitle: m.line.isEmpty ? null : Text(m.line),
                  // A click opens it too: the pin is there to get in
                  // quickly (owner's check on the Mac, 2026-12-26).
                  onTap: () => openMatter(m.id),
                ),
              ),
          ],
        ),
      _AgendaCard(
        day: day,
        line: view.agenda.line,
        firstIndex: agendaStart,
        triages: triages,
      ),
      if (step != null) _NextStepCard(index: stepIndex, step: step),
      if (pending.isNotEmpty)
        SectionCard(
          icon: Icons.nightlight_outlined,
          title: 'Na wieczór',
          line: 'Agent nie wiedział, co z tym zrobić. Wybierz albo „Nic”.',
          children: [
            for (final (i, p) in pending.indexed)
              _PendingTile(index: pendingStart + i, item: p),
          ],
        ),
    ];
    final wait = toneColors(context, SignalTone.waiting)!;
    final right = <Widget>[
      // The day's food and shopping open their sections, by a click and by
      // Enter (Z3 D2; the owner's "z dziś dobrze było by przejść także do
      // jedzenia"); ⌘[ comes back.
      KeyRow(
        index: foodIndex,
        id: 'food',
        onOpen: () => selectSection(ref, DeskSection.jedzenie),
        child: _FoodCard(
          food: view.food,
          onOpen: () => selectSection(ref, DeskSection.jedzenie),
        ),
      ),
      if (waiting.isNotEmpty)
        SectionCard(
          key: const Key('today-waiting'),
          icon: Icons.hourglass_empty,
          title: 'Czeka na kogoś',
          ink: wait.ink,
          fill: wait.fill,
          children: [
            for (final (i, m) in waiting.indexed)
              _MatterRow(
                index: waitingStart + i,
                matter: m,
                onOpen: () => openMatter(m.id),
              ),
          ],
        ),
      if (underWay.isNotEmpty)
        SectionCard(
          icon: Icons.topic_outlined,
          title: 'Sprawy w toku',
          children: [
            for (final (i, m) in underWay.indexed)
              _MatterRow(
                index: underWayStart + i,
                matter: m,
                onOpen: () => openMatter(m.id),
              ),
          ],
        ),
      KeyRow(
        index: shoppingIndex,
        id: 'shopping',
        onOpen: () => selectSection(ref, DeskSection.zakupy),
        child: SectionCard(
          key: const Key('today-shopping'),
          icon: Icons.shopping_cart_outlined,
          title: 'Zakupy',
          line: view.shopping.line,
          onOpen: () => selectSection(ref, DeskSection.zakupy),
        ),
      ),
      if (moved + opened > 0) ...[
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: FoldRow(
            fold: _recentFold,
            index: recentIndex,
            icon: Icons.history,
            title: 'Ostatnio ruszone i otwierane',
          ),
        ),
        if (recentOpen) ...[
          _MovedCard(
            firstIndex: movedStart,
            onOpen: (row) => _openAgain(context, ref, switch (row.subject) {
              MovedSubject.matter => OpenedKind.matter,
              MovedSubject.commitment => OpenedKind.commitment,
              MovedSubject.conversation => OpenedKind.conversation,
            }, row.id),
          ),
          OpenedCard(
            firstIndex: openedStart,
            onOpen: (row) => _openAgain(context, ref, row.kind, row.id),
          ),
        ],
      ],
    ];
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: box.maxWidth < 900
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [...left, ...right],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 17,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: left,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: right,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  static const _recentFold = 'today-recent';
}

/// The minutes of "15:00"; null for no hour ("cały dzień").
int? _minutes(String time) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(time);
  return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
}

/// The day's rows as they stand (Z13): the current ones, whole-day meetings
/// first, then by the hour, then those of no hour; and the late ones.
({List<TodayItem> current, List<TodayItem> late}) splitDay(
  List<TodayItem> items,
) {
  int place(TodayItem i) =>
      _minutes(i.time) ?? (i.isTask ? 24 * 60 : -1);
  final current = [for (final i in items) if (!i.late.isLate) i].indexed
      .toList()
    // In PA's order where the hour does not decide.
    ..sort((a, b) {
      final by = place(a.$2).compareTo(place(b.$2));
      return by != 0 ? by : a.$1.compareTo(b.$1);
    });
  return (
    current: [for (final (_, i) in current) i],
    late: [for (final i in items) if (i.late.isLate) i],
  );
}

/// "Na dziś", with the hour it is now between the rows, and "Zaległe" under
/// them.
class _AgendaCard extends ConsumerStatefulWidget {
  const _AgendaCard({
    required this.day,
    required this.line,
    required this.firstIndex,
    required this.triages,
  });

  final ({List<TodayItem> current, List<TodayItem> late}) day;
  final String line;

  /// The first row's place for the list keys.
  final int firstIndex;
  final Map<String, Triage> triages;

  @override
  ConsumerState<_AgendaCard> createState() => _AgendaCardState();
}

class _AgendaCardState extends ConsumerState<_AgendaCard> {
  /// Moves the line of the present hour.
  late final Timer _minute = Timer.periodic(const Duration(minutes: 1), (_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _minute;
  }

  @override
  void dispose() {
    _minute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (:current, :late) = widget.day;
    final now = ref.watch(todayClockProvider)();
    final minute = now.hour * 60 + now.minute;
    // Before the first row still to come; after the last hour when all of
    // them passed. A day of no hours has no line.
    final hours = [for (final i in current) _minutes(i.time)];
    var nowAt = hours.indexWhere((h) => h != null && h >= minute);
    if (nowAt < 0) nowAt = hours.lastIndexWhere((h) => h != null) + 1;
    final timed = hours.any((h) => h != null);
    // Each row by what it is, not by its place: the line of the present hour
    // passing it does not close what is open in it.
    final seen = <String, int>{};
    Key rowKey(TodayItem i) {
      final name = '${i.key}|${i.scheduledFor}|${i.time}|${i.title}';
      final n = seen[name] = (seen[name] ?? 0) + 1;
      return ValueKey('$name|$n');
    }

    Widget tile(int i, TodayItem item) => Padding(
      key: rowKey(item),
      padding: const EdgeInsets.only(bottom: 6),
      child: _AgendaTile(
        index: widget.firstIndex + i,
        item: item,
        triage: widget.triages[item.routineId],
      ),
    );
    return SectionCard(
      icon: Icons.event_note_outlined,
      title: 'Na dziś',
      // PA's "Na dziś nic." belongs over the late rows too.
      line: current.isEmpty && widget.line.isEmpty
          ? 'Na dziś nic nowego.'
          : widget.line,
      children: [
        const SizedBox(height: 8),
        for (final (i, item) in current.indexed) ...[
          if (timed && i == nowAt) _NowLine(now),
          tile(i, item),
        ],
        if (timed && nowAt == current.length) _NowLine(now),
        if (late.isNotEmpty) ...[
          LateHeading(late.length, late: gravest(late.map((i) => i.late))),
          for (final (i, item) in late.indexed) tile(current.length + i, item),
        ],
      ],
    );
  }
}

/// The present hour across the day's rows.
class _NowLine extends StatelessWidget {
  const _NowLine(this.now);

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String two(int n) => n.toString().padLeft(2, '0');
    return Container(
      key: const Key('today-now'),
      margin: const EdgeInsets.only(top: 2, bottom: 8),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.primary, width: 2)),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
        ),
        child: Text(
          'teraz ${two(now.hour)}:${two(now.minute)}',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: scheme.onPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// What is left to eat today: the number, a bar and the next meal; PA's
/// sentence when there is no target.
class _FoodCard extends StatelessWidget {
  const _FoodCard({required this.food, required this.onOpen});

  final TodayFood food;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = food.leftKcal;
    final max = food.kcalMax ?? 0;
    final next = food.nextMeal;
    final number = food.hasTarget && left != null;
    final ink = toneColors(context, switch (food.warning) {
      FoodWarning.none => SignalTone.moved,
      FoodWarning.low => SignalTone.late,
      FoodWarning.over => SignalTone.overdue,
    })!.ink;
    return SectionCard(
      key: const Key('today-food'),
      icon: Icons.restaurant_outlined,
      title: 'Jedzenie',
      line: number ? '' : food.line,
      onOpen: onOpen,
      children: [
        if (number) ...[
          const SizedBox(height: 4),
          Semantics(
            label: food.line,
            excludeSemantics: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${left.abs()}',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(
                    text: left < 0
                        ? ' kcal ponad cel'
                        : food.warning == FoodWarning.low
                        ? ' kcal zostało, mniej niż zapas'
                        : ' kcal zostało',
                  ),
                ],
              ),
            ),
          ),
          if (max > 0)
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(
                  // How much of the day's target is eaten.
                  value: ((max - left) / max).clamp(0, 1).toDouble(),
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(4),
                  color: ink,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ),
        ],
        if (next != null)
          Text(
            'Następny posiłek: ${next.name}',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
          ),
      ],
    );
  }
}

/// A matter on the right of Dziś. Enter or a click opens its page (A24 D4;
/// the click on the owner's word, 2026-12-26).
class _MatterRow extends StatelessWidget {
  const _MatterRow({
    required this.index,
    required this.matter,
    required this.onOpen,
  });

  final int index;
  final TodayMatter matter;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final m = matter;
    return KeyRow(
      index: index,
      id: 'matter-${m.id}',
      onOpen: onOpen,
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        onTap: onOpen,
        title: Text(m.title),
        subtitle: m.line.isEmpty && m.moved == null && m.nature == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.line.isNotEmpty) Text(m.line),
                  if (m.nature != null)
                    NatureMark(
                      subject: NatureSubject.matter,
                      id: m.id,
                      nature: m.nature,
                    ),
                  if (m.moved case final moved?) MovedLine(moved),
                ],
              ),
      ),
    );
  }
}

class _AgendaTile extends ConsumerStatefulWidget {
  const _AgendaTile({required this.index, required this.item, this.triage});

  /// The row's place for the list keys (A24 D4).
  final int index;
  final TodayItem item;

  /// The open triage of the row's commitment: its buttons under the row.
  final Triage? triage;

  @override
  ConsumerState<_AgendaTile> createState() => _AgendaTileState();
}

class _AgendaTileState extends ConsumerState<_AgendaTile> {
  bool _busy = false;

  /// Sends the call PA put in the day view, as the phone does (A9), then
  /// reads the day again. After a tick the snackbar offers "Cofnij", which
  /// sends the view's undo (the row leaves Dziś, as on the phone).
  Future<void> _run(TodayAction action, String done, String failed) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final undo = widget.item.undo;
    final repo = ref.read(todayRepositoryProvider);
    // Cofnij may be pressed after the row, or Dziś, is gone (A24 D7).
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await repo.run(action);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('$done: ${widget.item.title}'),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: 'Cofnij',
                  onPressed: () async {
                    try {
                      await repo.run(undo);
                    } on Object catch (e) {
                      messenger.showSnackBar(
                        SnackBar(content: Text('Nie cofnięto: $e')),
                      );
                    }
                    container.invalidate(todayProvider);
                  },
                ),
        ),
      );
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('$failed: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
      container.invalidate(todayProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final done = item.done;
    final skip = item.skip;
    // The task's matter, from the day's agenda (the day view has none).
    final matters = ref.watch(todayMattersProvider).valueOrNull ?? const {};
    final matter = item.isTask ? matters[item.routineId] : null;
    final matterId = matter?.matterId;
    // Read the day again after a page opened from the row is closed.
    final container = ProviderScope.containerOf(context, listen: false);
    void reread() {
      container.invalidate(todayProvider);
      container.invalidate(openTriagesProvider);
    }

    final open = item.isTask && item.routineId.isNotEmpty
        ? () => requestPage(
            ref,
            RoutinePageRequest(item.routineId, onClosed: reread),
          )
        : null;

    // The list keys (A24 D4): Enter opens a task's routine, Space is the
    // check (with its Cofnij). A click opens it too (Z3 D2).
    return KeyRow(
      index: widget.index,
      // A task has PA's key; a meeting has none, so its time and title
      // with its place name it (two all-day meetings shared one id: both
      // showed as under the cursor and ↓ could not pass them).
      id: item.key.isNotEmpty
          ? 'item-${item.key}'
          : 'meeting-${widget.index}-${item.time}-${item.title}',
      onOpen: open,
      onEdit: open == null
          ? null
          : () => requestPage(
              ref,
              RoutinePageRequest(item.routineId, edit: true, onClosed: reread),
            ),
      onDone: done == null || _busy
          ? null
          : () => _run(done, 'Zrobione', 'Nie odhaczono'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SignalRow(
            title: item.title,
            kind: item.nature?.kind ?? '',
            icon: item.isTask ? null : Icons.schedule,
            onTap: open,
            // A late row's note says since when; the hour it had is gone.
            when: item.late.isLate && item.note.isNotEmpty
                ? item.note
                : item.time,
            late: item.late,
            steps: item.steps,
            busy: _busy,
            subtitle: CommitmentSubtitle.maybe(
              note: item.late.isLate ? '' : item.note,
              mark: item.nature == null || item.routineId.isEmpty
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
                      key: Key('today-matter-${item.key}'),
                      matterId: matterId,
                      matterTitle: matter?.matterTitle ?? '',
                      onClosed: reread,
                      taskId: item.routineId,
                    ),
            ),
            actions: [
              if (done != null)
                IconButton(
                  key: Key('today-done-${item.key}'),
                  tooltip: 'Zrobione',
                  icon: const Icon(Icons.check),
                  onPressed: () => _run(done, 'Zrobione', 'Nie odhaczono'),
                ),
              // An open triage has its own answers under the row.
              if (skip != null && widget.triage == null && !item.isTriage)
                NotDoneButton(
                  key: Key('today-skip-${item.key}'),
                  routineId: item.routineId,
                  name: item.title,
                  kind: item.routineKind ?? RoutineKind.recurring,
                  scheduledFor: item.scheduledFor,
                  onStored: reread,
                ),
              // A task only: a meeting is not a commitment to talk through.
              if (item.isTask)
                TalkAboutButton(
                  key: Key('today-talk-${item.key}'),
                  name: item.title,
                  matterId: matterId,
                  matterTitle: matter?.matterTitle,
                  onClosed: reread,
                ),
            ],
          ),
          if (widget.triage case final t?)
            TriageButtons(
              triage: t,
              onChanged: () => ref.invalidate(todayProvider),
            ),
        ],
      ),
    );
  }
}

/// The hint of a matter's next step (A27; the owner's "na Dziś może być
/// podpowiedź następnego kroku"): PA's pick, the next task of the most
/// recently active open matter's tree that the agenda above does not
/// already list. Its matter with the path opens the matter's page;
/// "Porozmawiaj" opens a talk in that matter. A hint only: it is ticked off
/// in its matter.
class _NextStepCard extends ConsumerWidget {
  const _NextStepCard({required this.index, required this.step});

  /// The row's place for the list keys (A28 D5): Enter opens the matter.
  final int index;
  final TodayNextStep step;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final container = ProviderScope.containerOf(context, listen: false);
    void reread() => container.invalidate(todayProvider);
    final due = step.dueOn;
    return SectionCard(
      icon: Icons.lightbulb_outline,
      title: 'Następny krok',
      children: [
        KeyRow(
          index: index,
          id: 'next-step-${step.matterId}',
          onOpen: () => requestPage(
            ref,
            MatterPageRequest(step.matterId, onClosed: reread),
          ),
          child: ListTile(
            key: const Key('today-next-step'),
            dense: true,
            onTap: () => requestPage(
              ref,
              MatterPageRequest(step.matterId, onClosed: reread),
            ),
            leading: const Icon(Icons.subdirectory_arrow_right),
            title: Text(step.title),
            subtitle: CommitmentSubtitle.maybe(
              note: due == null ? null : 'na ${_shortDay(due)}',
              matter: CommitmentMatterLink(
                key: const Key('today-next-step-matter'),
                matterId: step.matterId,
                matterTitle: step.matterTitle,
                path: step.path,
                onClosed: reread,
              ),
            ),
            trailing: TalkAboutButton(
              key: const Key('today-next-step-talk'),
              name: step.title,
              matterId: step.matterId,
              matterTitle: step.matterTitle,
              onClosed: reread,
            ),
          ),
        ),
      ],
    );
  }

  static String _shortDay(String day) {
    final d = DateTime.tryParse(day);
    if (d == null) return day;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}';
  }
}

/// Goes back to a thing of "Ostatnio ruszone" or "Ostatnio otwierane"; Dziś is
/// read again when its page closes.
Future<void> _openAgain(
  BuildContext context,
  WidgetRef ref,
  OpenedKind kind,
  String id,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  void reread() => container.invalidate(todayProvider);
  switch (kind) {
    case OpenedKind.matter:
      requestPage(ref, MatterPageRequest(id, onClosed: reread));
    case OpenedKind.commitment:
      requestPage(ref, RoutinePageRequest(id, onClosed: reread));
    case OpenedKind.file:
      openTreePath(context, ref, id, isDir: false);
    case OpenedKind.conversation:
      // A row carries no session, which a thread needs to go on: the
      // conversation is found in PA's list first, as a matter's page does.
      final messenger = ScaffoldMessenger.maybeOf(context);
      try {
        final all = await ref.read(chatRepositoryProvider).listConversations();
        final found = all.where((c) => c.conversationId == id).firstOrNull;
        if (!context.mounted) return;
        if (found == null) {
          messenger?.showSnackBar(
            const SnackBar(content: Text('Tej rozmowy już nie ma')),
          );
          return;
        }
        requestPage(ref, ConversationPageRequest(found, onClosed: reread));
      } on Object catch (e) {
        messenger?.showSnackBar(
          SnackBar(content: Text('Nie otwarto rozmowy: $e')),
        );
      }
  }
}

/// "Ostatnio ruszone": the way back to what was worked on lately. The first
/// [_shown] rows, the rest behind a button that is a row of the keys too.
class _MovedCard extends ConsumerStatefulWidget {
  const _MovedCard({required this.firstIndex, required this.onOpen});

  /// The first row's place for the list keys.
  final int firstIndex;
  final void Function(MovedRow row) onOpen;

  @override
  ConsumerState<_MovedCard> createState() => _MovedCardState();
}

class _MovedCardState extends ConsumerState<_MovedCard> {
  static const _shown = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final rows =
        ref.watch(recentlyMovedProvider).valueOrNull ?? const <MovedRow>[];
    if (rows.isEmpty) return const SizedBox.shrink();
    final shown = _all ? rows : rows.take(_shown).toList();
    final more = rows.length - shown.length;
    final color = movedColor(context);
    void showAll() => setState(() => _all = true);
    return SectionCard(
      icon: Icons.trending_up,
      title: 'Ostatnio ruszone',
      children: [
        for (final (i, row) in shown.indexed)
          KeyRow(
            index: widget.firstIndex + i,
            id: 'moved-${row.subject.name}-${row.id}',
            onOpen: () => widget.onOpen(row),
            child: ListTile(
              key: Key('moved-${row.id}'),
              dense: true,
              leading: Icon(switch (row.subject) {
                MovedSubject.matter => Icons.topic_outlined,
                MovedSubject.commitment => Icons.task_alt,
                MovedSubject.conversation => Icons.forum_outlined,
              }),
              title: Text(row.title.isEmpty ? 'Bez tytułu' : row.title),
              subtitle: row.line.isEmpty
                  ? null
                  : Text(
                      row.line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // A talk alone is attention, not progress: not green.
                      style: row.subject == MovedSubject.conversation
                          ? null
                          : TextStyle(color: color),
                    ),
              onTap: () => widget.onOpen(row),
            ),
          ),
        if (more > 0)
          KeyRow(
            index: widget.firstIndex + shown.length,
            id: 'moved-more',
            onOpen: showAll,
            child: ListTile(
              key: const Key('moved-more'),
              dense: true,
              leading: const Icon(Icons.expand_more),
              title: Text('Jeszcze $more'),
              onTap: showAll,
            ),
          ),
      ],
    );
  }
}

/// Words put aside for the evening: one button per PA's guess, plus "Nic".
class _PendingTile extends ConsumerStatefulWidget {
  const _PendingTile({required this.index, required this.item});

  /// The row's place for the list keys (A28 D5): Tab goes round its guesses.
  final int index;
  final PendingUtterance item;

  @override
  ConsumerState<_PendingTile> createState() => _PendingTileState();
}

class _PendingTileState extends ConsumerState<_PendingTile> {
  bool _busy = false;

  Future<void> _settle(int? guess) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref.read(dayStoryRepositoryProvider).settle(widget.item.id, guess);
      ref.invalidate(todayProvider);
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
      ref.invalidate(eveningPendingProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = Theme.of(context);
    return KeyRow(
      index: widget.index,
      id: 'pending-${item.id}',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 8, 0, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('„${item.said}”', style: theme.textTheme.bodyMedium),
            Text('${item.day} ${item.at}', style: theme.textTheme.bodySmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var i = 0; i < item.guesses.length; i++)
                  OutlinedButton(
                    key: Key('pending-${item.id}-$i'),
                    onPressed: _busy ? null : () => _settle(i),
                    child: Text(item.guesses[i]),
                  ),
                TextButton(
                  key: Key('pending-${item.id}-none'),
                  onPressed: _busy ? null : () => _settle(null),
                  child: const Text('Nic'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
