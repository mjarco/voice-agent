import 'package:flutter/material.dart';

/// The file or the task chosen on a matter's page, between its chat and
/// Historia (Z9 D2; the owner's "podgląd plików i zadań między historią a
/// chatem"). Of one height whatever it shows, so walking the rows does not
/// move Historia; longer content scrolls inside. A task is edited in it (Z10).
class MatterPreview extends StatelessWidget {
  const MatterPreview({
    super.key,
    required this.id,
    required this.title,
    required this.onOpen,
    required this.onClose,
    required this.child,
    this.actions = const [],
    this.notice,
  });

  static const double height = 440;

  /// What of [height] is left under the title row and inside the padding.
  static const double contentHeight = 360;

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
