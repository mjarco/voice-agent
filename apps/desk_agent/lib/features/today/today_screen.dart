import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/day_story.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/routine.dart' show stepsCount, RoutineKind;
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

class _TodayBody extends ConsumerWidget {
  const _TodayBody({required this.view});

  final TodayView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final triages = ref.watch(openTriagesProvider).valueOrNull ?? const {};
    final pending =
        ref.watch(eveningPendingProvider).valueOrNull ??
        const <PendingUtterance>[];
    // One sequence for the list keys, in the order the blocks stand (A28
    // D5): the pinned matters (ADR-CORE-158 of personal-agent), the agenda,
    // the next step, the words for the evening, the food, the matters, what
    // moved lately, what was opened, the shopping. A row's buttons are its
    // reactions, reached by Tab on the row under the cursor (D4); an open
    // triage's two buttons belong to its commitment's row.
    final pinned = view.matters.pinned;
    final agenda = view.agenda.items;
    final agendaStart = pinned.length;
    final step = view.nextStep;
    final stepIndex = agendaStart + agenda.length;
    final pendingStart = stepIndex + (step == null ? 0 : 1);
    final foodIndex = pendingStart + pending.length;
    final mattersStart = foodIndex + 1;
    final movedStart = mattersStart + view.matters.items.length;
    final moved = ref.watch(recentlyMovedProvider).valueOrNull?.length ?? 0;
    // After every row the cards of what moved and what was opened can have.
    final openedStart = movedStart + moved + 1;
    final opened = ref.watch(recentlyOpenedProvider).valueOrNull?.length ?? 0;
    final shoppingIndex = openedStart + opened + 1;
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        if (view.title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(view.title, style: theme.textTheme.titleLarge),
          ),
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
        SectionCard(
          icon: Icons.event_note_outlined,
          title: 'Agenda',
          line: view.agenda.line,
          children: [
            for (final (i, item) in agenda.indexed)
              _AgendaTile(
                index: agendaStart + i,
                item: item,
                triage: triages[item.routineId],
              ),
          ],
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
        // The day's food and shopping open their sections, by a click and by
        // Enter (Z3 D2; the owner's "z dziś dobrze było by przejść także do
        // jedzenia"); ⌘[ comes back.
        KeyRow(
          index: foodIndex,
          id: 'food',
          onOpen: () => selectSection(ref, DeskSection.jedzenie),
          child: SectionCard(
            key: const Key('today-food'),
            icon: Icons.restaurant_outlined,
            title: 'Jedzenie',
            line: view.food.line,
            onOpen: () => selectSection(ref, DeskSection.jedzenie),
          ),
        ),
        SectionCard(
          icon: Icons.topic_outlined,
          title: 'Sprawy',
          children: [
            // Enter or a click on a matter opens its page (A24 D4; the
            // click on the owner's word, 2026-12-26).
            for (final (i, m) in view.matters.items.indexed)
              KeyRow(
                index: mattersStart + i,
                id: 'matter-${m.id}',
                onOpen: () => openMatter(m.id),
                child: ListTile(
                  dense: true,
                  onTap: () => openMatter(m.id),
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
              ),
          ],
        ),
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
      ],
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
          RowTap(
            onTap: open,
            child: ListTile(
              dense: true,
              leading: Icon(
                item.isTask ? Icons.check_circle_outline : Icons.schedule,
                color: lateColor(context, item.late),
              ),
              title: Text(item.title),
              subtitle: CommitmentSubtitle.maybe(
                note: item.note,
                steps: item.steps == null
                    ? null
                    : stepsCount(item.steps!.done, item.steps!.total),
                noteColor: lateColor(context, item.late),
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
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.time.isNotEmpty) Text(item.time),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else ...[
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
                  ],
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
            ),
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
