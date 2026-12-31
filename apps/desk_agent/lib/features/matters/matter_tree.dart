import 'package:flutter/material.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';

import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';

// Matters inside matters (A27; personal-agent's ADR-CORE-141): the tree built
// from the flat list PA sends, the words of a tree's progress, and the
// widgets the list and a matter's page share.

/// A matter with its mini matters below it, in the server's order.
class MatterTreeNode {
  MatterTreeNode(this.matter);

  final MatterSummary matter;
  final List<MatterTreeNode> children = [];

  String get id => matter.id;
}

/// The tree of [matters], in their order. A mini matter whose parent is not
/// in the list (another filter, or an older server) stands at the top, so
/// nothing listed is lost. An older server sends no parents: the result is
/// the flat list.
List<MatterTreeNode> buildMatterTree(List<MatterSummary> matters) {
  final nodes = {for (final m in matters) m.id: MatterTreeNode(m)};
  final roots = <MatterTreeNode>[];
  for (final m in matters) {
    final node = nodes[m.id]!;
    final parent = m.parentId == null ? null : nodes[m.parentId];
    if (parent == null || parent == node || _isBelow(parent, m.id, nodes)) {
      roots.add(node);
    } else {
      parent.children.add(node);
    }
  }
  return roots;
}

/// True when [node] has [id] among the matters above it: a cycle in what the
/// server sent, which PA refuses to store, kept from looping here anyway.
bool _isBelow(
  MatterTreeNode node,
  String id,
  Map<String, MatterTreeNode> nodes,
) {
  var at = node.matter.parentId;
  for (var i = 0; at != null && i < 64; i++) {
    if (at == id) return true;
    at = nodes[at]?.matter.parentId;
  }
  return false;
}

/// "Prezenty › Prezent dla mamy".
String pathLabel(Iterable<String> titles) =>
    titles.where((t) => t.trim().isNotEmpty).join(' › ');

/// "mini sprawa", "2 mini sprawy", "5 mini spraw".
String miniMattersCount(int n) {
  if (n == 1) return '1 mini sprawa';
  final tens = n % 100;
  final ones = n % 10;
  final few = ones >= 2 && ones <= 4 && (tens < 12 || tens > 14);
  return '$n mini ${few ? 'sprawy' : 'spraw'}';
}

/// The progress of a matter's whole tree in words: "2 z 5 zrobione · 1
/// zaległe", "3 czeka, bo sprawa zamknięta"; empty when it has no
/// commitments.
String progressLine(MatterProgress p) {
  if (p.isEmpty) return '';
  final total = p.done + p.open;
  return [
    if (total > 0) '${p.done} z $total zrobione',
    if (p.overdue > 0) '${p.overdue} zaległe',
    if (p.held > 0) '${p.held} czeka, bo sprawa zamknięta',
  ].join(' · ');
}

/// A day as `DD.MM`, from PA's `YYYY-MM-DD`.
String shortDay(String day) {
  final d = DateTime.tryParse(day);
  if (d == null) return day;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}';
}

/// The tree's next step as a line: its task, the mini matter it is in when
/// that is not [matterId] itself, and its day.
String nextStepLine(MatterStep s, {required String matterId}) {
  final due = s.dueOn;
  return [
    s.name,
    if (s.matterId != matterId && s.matterTitle.isNotEmpty)
      'w: ${s.matterTitle}',
    if (due != null) s.overdue ? 'od ${shortDay(due)}' : shortDay(due),
  ].join(' · ');
}

/// A matter's progress under its title: a thin bar of done against all, the
/// counts, and the tree's next step. Nothing when it has no commitments.
class MatterProgressView extends StatelessWidget {
  const MatterProgressView({
    super.key,
    required this.matter,
    this.dense = false,
  });

  final MatterSummary matter;

  /// A row of the tree: the counts and the step on one line each, smaller.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = matter.progress;
    if (p.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = p.done + p.open;
    final style = dense
        ? theme.textTheme.bodySmall
        : theme.textTheme.bodyMedium;
    final next = p.next;
    return Padding(
      key: Key('matter-progress-${matter.id}'),
      padding: EdgeInsets.only(top: dense ? 4 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (total > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              // The counts below say it in words; the bar is only a picture
              // (a progress bar's semantics take a number, not "1 z 4").
              child: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: p.done / total,
                    minHeight: dense ? 3 : 4,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: lateColor(context, p.late) ?? scheme.primary,
                  ),
                ),
              ),
            ),
          Text(
            progressLine(p),
            style: style?.copyWith(
              color: lateColor(context, p.late) ?? scheme.onSurfaceVariant,
            ),
          ),
          if (next != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.subdirectory_arrow_right,
                    size: dense ? 14 : 16,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Następne: ${nextStepLine(next, matterId: matter.id)}',
                      key: Key('matter-next-${matter.id}'),
                      style: style,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A matter's status as a small coloured badge.
class MatterStatusBadge extends StatelessWidget {
  const MatterStatusBadge({super.key, required this.status});

  final MatterStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (status) {
      MatterStatus.proposed => scheme.secondary,
      MatterStatus.active => scheme.primary,
      MatterStatus.waiting => scheme.tertiary,
      MatterStatus.paused => scheme.outline,
      MatterStatus.closed => scheme.outline,
      MatterStatus.unknown => scheme.outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// One mini matter as a row of a tree: its title, status and progress, its
/// own mini matters below it, indented. A tap opens it ([onOpen]); a matter
/// with mini matters folds them with its chevron. A closed one starts
/// folded, so a finished thread does not take the room of open ones.
class MiniMatterRow extends StatefulWidget {
  const MiniMatterRow({
    super.key,
    required this.node,
    required this.onOpen,
    this.signals = false,
  });

  /// In the look of the list of Sprawy (Z13): on its kind's colour.
  final bool signals;

  final MatterTreeNode node;
  final void Function(String id) onOpen;

  @override
  State<MiniMatterRow> createState() => _MiniMatterRowState();
}

class _MiniMatterRowState extends State<MiniMatterRow> {
  late bool _open = widget.node.matter.status != MatterStatus.closed;

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final m = node.matter;
    final theme = Theme.of(context);
    final closed = m.status == MatterStatus.closed;
    final color = kindColor(context, m.nature?.kind ?? '');
    Widget ground(Widget row) => !widget.signals
        ? row
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Material(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
              clipBehavior: Clip.antiAlias,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: color, width: 4)),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, right: 4),
                  child: row,
                ),
              ),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ground(
          InkWell(
            key: Key('matter-tree-row-${m.id}'),
            onTap: () => widget.onOpen(m.id),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 28,
                    child: node.children.isEmpty
                        ? Icon(
                            Icons.subdirectory_arrow_right,
                            size: 18,
                            color: theme.colorScheme.outline,
                          )
                        : IconButton(
                            key: Key('matter-tree-fold-${m.id}'),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 24,
                              minHeight: 24,
                            ),
                            iconSize: 20,
                            tooltip: _open
                                ? 'Zwiń mini sprawy'
                                : 'Rozwiń mini sprawy',
                            icon: Icon(
                              _open ? Icons.expand_more : Icons.chevron_right,
                            ),
                            onPressed: () => setState(() => _open = !_open),
                          ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: closed ? theme.colorScheme.outline : null,
                          ),
                        ),
                        // Folded here, or below what this list holds (a
                        // matter's page lists one level): the count says so.
                        if ((!_open && node.children.isNotEmpty) ||
                            (node.children.isEmpty && m.children.isNotEmpty))
                          Text(
                            miniMattersCount(
                              node.children.isEmpty
                                  ? m.children.length
                                  : node.children.length,
                            ),
                            style: theme.textTheme.bodySmall,
                          ),
                        if (m.nature != null)
                          NatureMark(
                            subject: NatureSubject.matter,
                            id: m.id,
                            nature: m.nature,
                          ),
                        if (m.moved case final moved?) MovedLine(moved),
                        MatterProgressView(matter: m, dense: true),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  MatterStatusBadge(status: m.status),
                ],
              ),
            ),
          ),
        ),
        if (_open && node.children.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 20),
            child: _TreeRule(
              children: [
                for (final c in node.children)
                  MiniMatterRow(
                    node: c,
                    onOpen: widget.onOpen,
                    signals: widget.signals,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The rows of one level below a matter, with a line on their left.
class _TreeRule extends StatelessWidget {
  const _TreeRule({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 2,
          ),
        ),
      ),
      padding: const EdgeInsets.only(left: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// The mini matters of a matter, one level, as tree rows under a rule.
class MiniMatterRows extends StatelessWidget {
  const MiniMatterRows({
    super.key,
    required this.nodes,
    required this.onOpen,
    this.onEdit,
    this.firstKeyIndex,
    this.signals = false,
  });

  /// As [MiniMatterRow.signals].
  final bool signals;

  final List<MatterTreeNode> nodes;
  final void Function(String id) onOpen;

  /// E on a row of the key list (Z7 D1).
  final void Function(MatterSummary matter)? onEdit;

  /// When set, each row is a row of its page's key list (A24's keys) from
  /// this index on: ↑ ↓ reach it and Enter opens it.
  final int? firstKeyIndex;

  @override
  Widget build(BuildContext context) {
    if (nodes.isEmpty) return const SizedBox.shrink();
    final first = firstKeyIndex;
    return _TreeRule(
      children: [
        for (final (i, n) in nodes.indexed)
          if (first == null)
            MiniMatterRow(node: n, onOpen: onOpen, signals: signals)
          else
            KeyRow(
              index: first + i,
              id: 'mini-${n.id}',
              onOpen: () => onOpen(n.id),
              onEdit: onEdit == null ? null : () => onEdit!(n.matter),
              child: MiniMatterRow(node: n, onOpen: onOpen, signals: signals),
            ),
      ],
    );
  }
}

/// What the owner reads when PA refuses a write of the tree. PA's own
/// message is Polish for a taken title or a link; for the tree's refusals it
/// is English (`matter: closed`), so those are said here.
String matterErrorText(Object e) {
  if (e is MatterRefusedException) {
    return switch (e.code) {
      // A write under a closed matter: its own, or one above it.
      'matter_closed' =>
        'sprawa (albo ta, w której leży) jest zamknięta; najpierw ją wznów',
      'has_mini_matters' =>
        'sprawa ma mini sprawy; najpierw je przenieś albo usuń',
      'invalid_request'
          when e.message.contains('cycle') ||
              e.message.contains('below') ||
              e.message.contains('itself') =>
        'sprawy nie można przenieść pod nią samą ani pod jej mini sprawę',
      _ => e.message,
    };
  }
  return e is MattersException ? e.message : '$e';
}

/// The matters above this one, the top-level first, each a link to its page:
/// "Prezenty › Prezent dla mamy ›" over a mini matter's title.
class MatterPathBar extends StatelessWidget {
  const MatterPathBar({super.key, required this.path, required this.onOpen});

  final List<MatterRef> path;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            Icons.account_tree_outlined,
            size: 16,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(width: 4),
          for (final p in path) ...[
            TextButton(
              key: Key('matter-path-${p.id}'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => onOpen(p.id),
              child: Text(p.title.isEmpty ? 'Sprawa' : p.title),
            ),
            Text('›', style: theme.textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}

/// A titled card of a matter's page with its buttons on the title row, in
/// the look of the page's other blocks.
class MatterPageCard extends StatelessWidget {
  const MatterPageCard({
    super.key,
    required this.title,
    this.actions = const [],
    required this.children,
  });

  final String title;
  final List<Widget> actions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  ...actions,
                ],
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}
