import 'package:flutter/material.dart';

import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/matters/matter_words.dart';

/// The file or the task chosen on a matter's page, between its chat and
/// Historia (Z9 D2; the owner's "podgląd plików i zadań między historią a
/// chatem"). Of one height whatever it shows, so walking the rows does not
/// move Historia; longer content scrolls inside.
class MatterPreview extends StatelessWidget {
  const MatterPreview({
    super.key,
    required this.id,
    required this.title,
    required this.onOpen,
    required this.onClose,
    required this.child,
  });

  static const double height = 340;

  /// What of [height] is left under the title row and inside the padding.
  static const double contentHeight = 260;

  /// What is shown: another one starts at its top.
  final String id;
  final String title;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('matter-preview'),
      margin: const EdgeInsets.only(bottom: 16),
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      key: const Key('matter-preview-title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Tooltip(
                    message: 'Enter albo dwuklik na wierszu',
                    child: TextButton(
                      key: const Key('matter-preview-open'),
                      onPressed: onOpen,
                      child: const Text('Otwórz'),
                    ),
                  ),
                  IconButton(
                    key: const Key('matter-preview-close'),
                    tooltip: 'Zamknij podgląd',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(id),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Align(alignment: Alignment.topLeft, child: child),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A task as it is previewed: its term, description and steps, to read. It is
/// changed on its page.
class TaskPreview extends StatelessWidget {
  const TaskPreview({super.key, required this.task});

  final MatterTask task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = task.routine;
    final about = r.description ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [task.when, ?r.startTime].join(' · '),
          key: const Key('task-preview-term'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: lateColor(context, task.late),
          ),
        ),
        if (about.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(about, key: const Key('task-preview-description')),
        ],
        if (r.steps.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final s in r.steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    s.done
                        ? Icons.check_box_outlined
                        : Icons.check_box_outline_blank,
                    size: 18,
                    semanticLabel: s.done ? 'zrobiony' : 'do zrobienia',
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.text,
                      style: s.done
                          ? TextStyle(color: theme.colorScheme.outline)
                          : null,
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (about.isEmpty && r.steps.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Bez opisu i kroków.',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
