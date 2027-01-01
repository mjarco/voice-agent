import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/panel_sizes.dart';

/// The file or the task chosen on a matter's or a task's page (Z9 D2, Z16; the
/// owner's "podgląd plików i zadań"). Of one height whatever it shows, set by
/// its lower edge, so walking the rows moves nothing; longer content scrolls
/// inside. A task is edited in it (Z10).
class PreviewCard extends ConsumerWidget {
  const PreviewCard({
    super.key,
    required this.id,
    required this.name,
    required this.title,
    required this.onOpen,
    required this.onClose,
    required this.child,
    this.actions = const [],
    this.notice,
  });

  static const double height = 440;

  /// What the title row and the padding take of the height.
  static const double frame = 80;

  /// The height drawn for the card [name].
  static double heightOf(WidgetRef ref, String name) =>
      ResizableHeight.of(ref, name, height, min: least);
  static const double least = 200;

  /// Its name in [panelSizesProvider].
  final String name;

  /// What is shown: another one starts at its top.
  final String id;

  /// Its name: a text, or a task's field.
  final Widget title;

  /// In place of "Otwórz": what to do with unsaved text.
  final List<Widget> actions;

  /// Above what scrolls: why it was not saved.
  final Widget? notice;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ResizableHeight(
      name: name,
      initial: height,
      min: least,
      child: Card(
        key: const Key('matter-preview'),
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 8),
                  if (actions.isNotEmpty)
                    ...actions
                  else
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
            ?notice,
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
