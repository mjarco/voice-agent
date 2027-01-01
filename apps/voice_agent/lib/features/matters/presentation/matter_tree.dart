import 'package:flutter/material.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:voice_agent/core/widgets/nature.dart';

// Matters inside matters (ADR-CORE-141 of personal-agent), to read: the words
// are desk-agent's (`matter_tree.dart` there), as an app cannot import the
// other.

/// The matters the list shows: the top-level ones. A mini matter whose parent
/// is not listed (an older server, another status) stays, so none is lost.
List<MatterSummary> topMatters(List<MatterSummary> matters) {
  final ids = {for (final m in matters) m.id};
  return [
    for (final m in matters)
      if (m.parentId == null || !ids.contains(m.parentId)) m,
  ];
}

/// "1 mini sprawa", "2 mini sprawy", "5 mini spraw".
String miniMattersCount(int n) {
  if (n == 1) return '1 mini sprawa';
  final tens = n % 100;
  final ones = n % 10;
  final few = ones >= 2 && ones <= 4 && (tens < 12 || tens > 14);
  return '$n mini ${few ? 'sprawy' : 'spraw'}';
}

/// The commitments of the whole tree in words: "2 z 5 zrobione · 1 zaległe";
/// empty without any.
String progressLine(MatterProgress p) {
  final total = p.done + p.open;
  return [
    if (total > 0) '${p.done} z $total zrobione',
    if (p.overdue > 0) '${p.overdue} zaległe',
    if (p.held > 0) '${p.held} czeka, bo sprawa zamknięta',
  ].join(' · ');
}

/// The tree's next task, with the mini matter it is in: "Kupić farbę · w:
/// Kuchnia · 04.01".
String nextTaskLine(MatterStep s, {required String matterId}) {
  final due = DateTime.tryParse(s.dueOn ?? '');
  final day = due == null
      ? null
      : '${due.day.toString().padLeft(2, '0')}.${due.month.toString().padLeft(2, '0')}';
  return [
    s.name,
    if (s.matterId != matterId && s.matterTitle.isNotEmpty)
      'w: ${s.matterTitle}',
    if (day != null) s.overdue ? 'od $day' : day,
  ].join(' · ');
}

/// What closing the matter of [d] takes with it, or null when nothing would
/// be closed or held unsaid.
String? closingTakes(MatterDetail d) {
  final minis = d.miniMatters
      .where((m) => m.status != MatterStatus.closed)
      .length;
  final open = d.matter.progress.open;
  if (minis == 0 && open == 0) return null;
  return [
    if (minis > 0) 'Zamknie się razem z tym, co pod nią: ${miniMattersCount(minis)}.',
    if (open > 0) 'Otwarte zadania ($open) poczekają, aż otworzysz ją ponownie.',
  ].join(' ');
}

/// A bar of done against all, the counts and the next task; nothing when the
/// tree has no commitments.
class MatterProgressView extends StatelessWidget {
  const MatterProgressView({
    super.key,
    required this.matter,
    this.next = true,
  });

  final MatterSummary matter;
  final bool next;

  @override
  Widget build(BuildContext context) {
    final p = matter.progress;
    if (p.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = p.late.isLate ? lateColor(context, p.late) : null;
    final total = p.done + p.open;
    final step = next ? p.next : null;
    return Padding(
      key: Key('matter-progress-${matter.id}'),
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (total > 0)
            // The counts below say it in words.
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: p.done / total,
                  minHeight: 3,
                  backgroundColor: scheme.onSurface.withValues(alpha: 0.10),
                  color: color ?? scheme.primary,
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            progressLine(p),
            style: theme.textTheme.bodySmall?.copyWith(
              color: color ?? scheme.onSurfaceVariant,
            ),
          ),
          if (step != null)
            Text(
              'Następne: ${nextTaskLine(step, matterId: matter.id)}',
              key: Key('matter-next-${matter.id}'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

/// "Remont › Kuchnia" over a mini matter's page: each opens its matter.
class MatterPathBar extends StatelessWidget {
  const MatterPathBar({super.key, required this.path, required this.onOpen});

  final List<MatterRef> path;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('matter-path'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final p in path) ...[
            TextButton(
              key: Key('matter-path-${p.id}'),
              onPressed: () => onOpen(p.id),
              child: Text(p.title),
            ),
            const Text('›'),
          ],
        ],
      ),
    );
  }
}
