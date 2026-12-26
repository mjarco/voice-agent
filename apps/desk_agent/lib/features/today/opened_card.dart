import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/opened.dart';

import 'package:desk_agent/core/openings/openings_providers.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/section_view.dart';

/// "Ostatnio otwierane" (P5): the way back to what was looked at in any of the
/// owner's apps, the latest first. The first [_shown] rows, the rest behind a
/// button that is a row of the keys too.
class OpenedCard extends ConsumerStatefulWidget {
  const OpenedCard({super.key, required this.firstIndex, required this.onOpen});

  /// The first row's place for the list keys.
  final int firstIndex;
  final void Function(OpenedRow row) onOpen;

  @override
  ConsumerState<OpenedCard> createState() => _OpenedCardState();
}

class _OpenedCardState extends ConsumerState<OpenedCard> {
  static const _shown = 5;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final rows =
        ref.watch(recentlyOpenedProvider).valueOrNull ?? const <OpenedRow>[];
    if (rows.isEmpty) return const SizedBox.shrink();
    final shown = _all ? rows : rows.take(_shown).toList();
    final more = rows.length - shown.length;
    final now = DateTime.now();
    void showAll() => setState(() => _all = true);
    return SectionCard(
      icon: Icons.history,
      title: 'Ostatnio otwierane',
      children: [
        for (final (i, row) in shown.indexed)
          KeyRow(
            index: widget.firstIndex + i,
            id: 'opened-${row.kind.name}-${row.id}',
            onOpen: row.gone ? null : () => widget.onOpen(row),
            child: ListTile(
              key: Key('opened-${row.id}'),
              dense: true,
              enabled: !row.gone,
              leading: Icon(switch (row.kind) {
                OpenedKind.matter => Icons.topic_outlined,
                OpenedKind.commitment => Icons.task_alt,
                OpenedKind.conversation => Icons.forum_outlined,
                OpenedKind.file => Icons.description_outlined,
              }),
              title: Text(
                row.title.isEmpty ? 'Bez tytułu' : row.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(row.line(now)),
              onTap: row.gone ? null : () => widget.onOpen(row),
            ),
          ),
        if (more > 0)
          KeyRow(
            index: widget.firstIndex + shown.length,
            id: 'opened-more',
            onOpen: showAll,
            child: ListTile(
              key: const Key('opened-more'),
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
