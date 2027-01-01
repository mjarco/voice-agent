import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/matters/matter_dialogs.dart';
import 'package:desk_agent/features/matters/matter_order.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matter_tree.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

/// Sprawy — the owner's matters (things that run over days with a state).
/// Since A11 a place to write from: "Nowa" opens a matter, the review's
/// proposals are accepted or dropped on their cards, and a card opens the
/// matter's page. Since A27 a tree: each top-level matter holds its
/// mini matters below it, and every matter shows the progress of its whole
/// tree (an older server sends no parents: the flat list as before).
class MattersScreen extends ConsumerWidget {
  const MattersScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final matters = ref.watch(mattersProvider);
    // ⌘N a new matter, ⌘R read again (A24 D3).
    return ShortcutScope(
      newLabel: 'Nowa sprawa',
      onNew: () => _newMatter(context, ref),
      onRefresh: () => ref.invalidate(mattersProvider),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Sprawy',
            onRefresh: () => ref.invalidate(mattersProvider),
            busy: matters.isLoading,
            actions: [
              const MatterOrderButton(),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('matters-new'),
                onPressed: () => _newMatter(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Nowa'),
              ),
              const SizedBox(width: 4),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: matters.when(
              // Read again after a word on a row, the page stays.
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => SectionError(
                message: '$e',
                onRetry: () => ref.invalidate(mattersProvider),
              ),
              data: (lists) =>
                  _MattersBody(proposed: lists.proposed, items: lists.matters),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens a matter's page; the list is read again on return.
Future<void> openMatter(BuildContext context, WidgetRef ref, String id) async {
  await pushDeskPage<void>(
    context,
    MatterPageRequest(id),
    (_) => MatterPage(matterId: id),
  );
  ref.invalidate(mattersProvider);
}

Future<void> _newMatter(BuildContext context, WidgetRef ref) async {
  final form = await askNewMatter(context);
  if (form == null || !context.mounted) return;
  try {
    final saved = await ref
        .read(mattersRepositoryProvider)
        .createMatter(
          title: form.title,
          keywords: form.keywords,
          nextStep: form.nextStep,
        );
    ref.invalidate(mattersProvider);
    if (context.mounted) await openMatter(context, ref, saved.id);
  } catch (e) {
    if (context.mounted) {
      showMatterError(
        context,
        'otworzyć sprawy',
        e is MattersException ? e.message : '$e',
      );
    }
  }
}

class _MattersBody extends ConsumerWidget {
  const _MattersBody({required this.proposed, required this.items});

  final List<MatterSummary> proposed;
  final List<MatterSummary> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty && proposed.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.topic_outlined,
              size: 40,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text('Brak spraw.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    // Four groups (Z13): what moves and what stands still on the left; what
    // waits for the owner's yes, what waits for somebody and, folded, what is
    // paused or closed on the right. A mini matter stays under its top-level
    // matter, whatever its own state.
    final roots = inOrder(
      buildMatterTree(items),
      ref.watch(matterOrderProvider),
    );
    bool resting(MatterTreeNode n) =>
        n.matter.status == MatterStatus.paused ||
        n.matter.status == MatterStatus.closed;
    bool waits(MatterTreeNode n) => n.matter.status == MatterStatus.waiting;
    final rest = roots.where(resting).toList();
    final waiting = roots.where(waits).toList();
    final open = roots.where((n) => !resting(n) && !waits(n)).toList();
    final still = open.where((n) => standsStill(n.matter)).toList();
    final moving = open.where((n) => !standsStill(n.matter)).toList();
    // The list keys (A24 D4) walk the left column, then the right one: Enter
    // opens the matter, E edits it. No ⌘⌫: a matter is closed or dropped on
    // its page, after a question. A mini matter opens by a click on its row,
    // or from its top-level matter's page.
    return LayoutBuilder(
      builder: (context, box) => _columns(
        context,
        ref,
        // One under the other, what waits for the owner's yes stays first.
        proposedFirst: box.maxWidth < SignalColumns.twoFrom,
        moving: moving,
        still: still,
        waiting: waiting,
        rest: rest,
      ),
    );
  }

  Widget _columns(
    BuildContext context,
    WidgetRef ref, {
    required bool proposedFirst,
    required List<MatterTreeNode> moving,
    required List<MatterTreeNode> still,
    required List<MatterTreeNode> waiting,
    required List<MatterTreeNode> rest,
  }) {
    final paused = rest
        .where((n) => n.matter.status == MatterStatus.paused)
        .length;
    final restOpen = ref.watch(foldOpenProvider(_restFold));
    final movingStart = proposedFirst ? proposed.length : 0;
    final stillStart = movingStart + moving.length;
    final proposedStart = proposedFirst ? 0 : stillStart + still.length;
    final waitingStart = proposed.length + moving.length + still.length;
    final restIndex = waitingStart + waiting.length;
    List<Widget> rows(List<MatterTreeNode> nodes, int from, {Color? color}) => [
      for (final (i, n) in nodes.indexed)
        KeyRow(
          key: ValueKey('matter-${n.id}'),
          index: from + i,
          id: n.id,
          onOpen: () => openMatter(context, ref, n.id),
          onEdit: () => _edit(context, n.matter),
          child: _MatterRow(matter: n.matter, nodes: n.children, color: color),
        ),
    ];
    final toReview = proposed.isEmpty
        ? null
        : SectionCard(
            icon: Icons.rate_review_outlined,
            title: 'Do przejrzenia',
            count: proposed.length,
            children: [
              const SizedBox(height: 8),
              for (final (i, m) in proposed.indexed)
                KeyRow(
                  key: ValueKey('matter-${m.id}'),
                  index: proposedStart + i,
                  id: m.id,
                  onOpen: () => openMatter(context, ref, m.id),
                  child: _MatterRow(
                    matter: m,
                    actions: ProposedActions(
                      idSuffix: m.id,
                      onAccept: (s) => _write(
                        context,
                        ref,
                        'przyjąć',
                        (r) => r.accept(m.id, s),
                      ),
                      onDrop: () async {
                        if (await confirmDrop(context) != true) return;
                        if (context.mounted) {
                          await _write(
                            context,
                            ref,
                            'odrzucić',
                            (r) => r.drop(m.id),
                          );
                        }
                      },
                    ),
                  ),
                ),
            ],
          );
    final wait = toneColors(context, SignalTone.waiting)!;
    return SignalColumns(
      name: 'matters',
      left: [
        if (proposedFirst) ?toReview,
        // Keyed: the proposals coming over it leave its branches as folded.
        SectionCard(
          key: const ValueKey('matters-open'),
          icon: Icons.trending_up,
          title: 'Ruszają się',
          count: moving.isEmpty ? null : moving.length,
          line: moving.isEmpty ? 'Żadna sprawa teraz się nie rusza.' : '',
          children: [
            const SizedBox(height: 8),
            ...rows(moving, movingStart),
            if (still.isNotEmpty) ...[
              GroupHeading(
                'Stoją w miejscu',
                icon: Icons.pause_circle_outline,
                line: '${still.length}',
              ),
              ...rows(still, stillStart),
            ],
          ],
        ),
      ],
      right: [
        if (!proposedFirst) ?toReview,
        if (waiting.isNotEmpty)
          SectionCard(
            key: const ValueKey('matters-waiting'),
            icon: Icons.hourglass_empty,
            title: 'Czeka na kogoś',
            count: waiting.length,
            ink: wait.ink,
            fill: wait.fill,
            children: [
              const SizedBox(height: 8),
              ...rows(waiting, waitingStart, color: wait.ink),
            ],
          ),
        if (rest.isNotEmpty)
          Card(
            key: const ValueKey('matters-rest'),
            margin: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FoldRow(
                  fold: _restFold,
                  index: restIndex,
                  icon: Icons.inventory_2_outlined,
                  title: 'Wstrzymane i zamknięte',
                  line: [
                    if (paused > 0) 'wstrzymane: $paused',
                    if (rest.length > paused)
                      'zamknięte: ${rest.length - paused}',
                  ].join(' · '),
                ),
                if (restOpen)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: rows(rest, restIndex + 1),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static const _restFold = 'matters-rest';

  Future<void> _edit(BuildContext context, MatterSummary m) async {
    // Taken now: the list may be read again, and gone, under the window.
    final container = ProviderScope.containerOf(context, listen: false);
    final saved = await editMatterFields(
      context,
      m,
      (e) => container
          .read(mattersRepositoryProvider)
          .editMatter(
            m.id,
            title: e.title,
            nextStep: e.nextStep,
            waitingFor: e.waitingFor,
            keywords: e.keywords,
          ),
    );
    if (saved) container.invalidate(mattersProvider);
  }

  Future<void> _write(
    BuildContext context,
    WidgetRef ref,
    String what,
    Future<void> Function(MattersRepository r) call,
  ) async {
    try {
      await call(ref.read(mattersRepositoryProvider));
    } catch (e) {
      if (context.mounted) {
        showMatterError(
          context,
          what,
          e is MattersException ? e.message : '$e',
        );
      }
    }
    ref.invalidate(mattersProvider);
  }
}

/// Whether an open matter stands in "Stoją w miejscu": personal-agent says
/// nothing happened on it for a while, and nothing in its tree moved in the
/// past week either.
bool standsStill(MatterSummary m) => m.standingStill && m.moved == null;

/// A matter as a row, its mini matters under it, indented (A27).
class _MatterRow extends ConsumerWidget {
  const _MatterRow({
    required this.matter,
    this.nodes = const [],
    this.actions,
    this.color,
  });

  final MatterSummary matter;
  final List<MatterTreeNode> nodes;
  final Widget? actions;

  /// In place of its kind's colour, in the card of those that wait.
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = matter.progress;
    final next = p.next;
    final total = p.done + p.open;
    final steps = total > 0 ? (done: p.done, total: total) : null;
    final overdue = p.overdue > 0
        ? SignalChip('${p.overdue} zaległe', tone: lateTone(p.late))
        : null;
    // The narrow card says that they wait: the words get the whole row.
    final narrow = color != null;
    return Padding(
      key: Key('matter-row-${matter.id}'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SignalRow(
            title: matter.title,
            kind: matter.nature?.kind ?? '',
            color: color,
            icon: (matter.nature?.kind ?? '').isEmpty
                ? Icons.topic_outlined
                : null,
            onTap: () => openMatter(context, ref, matter.id),
            steps: narrow ? null : steps,
            trailing: narrow
                ? null
                : Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      ?overdue,
                      MatterStatusBadge(status: matter.status),
                    ],
                  ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (narrow && (steps != null || overdue != null))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (steps != null) StepsMark(steps, color: color!),
                        ?overdue,
                      ],
                    ),
                  ),
                // A mini matter whose parent is not listed stands at the top:
                // the path says where it lives.
                if (matter.path.isNotEmpty)
                  Text('${pathLabel(matter.path.map((p) => p.title))} ›'),
                ..._detail(ref),
                if (next != null)
                  Text(
                    'Następne: ${nextStepLine(next, matterId: matter.id)}',
                    key: Key('matter-next-${matter.id}'),
                  ),
                if (p.held > 0) Text('${p.held} czeka, bo sprawa zamknięta'),
                if (matter.nature != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: NatureMark(
                      subject: NatureSubject.matter,
                      id: matter.id,
                      nature: matter.nature,
                    ),
                  ),
                if (matter.moved case final m?) MovedLine(m),
              ],
            ),
          ),
          if (nodes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 6),
              child: MiniMatterRows(
                nodes: nodes,
                signals: true,
                onOpen: (id) => openMatter(context, ref, id),
              ),
            ),
          if (actions != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: actions,
            ),
        ],
      ),
    );
  }

  List<Widget> _detail(WidgetRef ref) {
    final days = matter.daysStill(ref.read(mattersClockProvider)());
    return [
      if (matter.nextStep.isNotEmpty)
        Text('Następny krok: ${matter.nextStep}')
      else if (matter.lastEntry.isNotEmpty &&
          (matter.status != MatterStatus.waiting || matter.waitingFor.isEmpty))
        Text(matter.lastEntry, maxLines: 2, overflow: TextOverflow.ellipsis),
      if (matter.status == MatterStatus.waiting && matter.waitingFor.isNotEmpty)
        Text('Czeka na: ${matter.waitingFor}'),
      if (matter.standingStill)
        Text(
          days == null || days == 0
              ? 'Stoi w miejscu'
              : 'Stoi w miejscu · ostatnio $days ${days == 1 ? 'dzień' : 'dni'} temu',
        ),
    ];
  }
}
