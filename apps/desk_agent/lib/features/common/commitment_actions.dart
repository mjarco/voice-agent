import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/page_request.dart';

/// The matter a commitment belongs to, beside the commitment in Agenda and
/// Dziś (A23): its title as a link that opens the matter's page beside the
/// rail. [onClosed] reads the row's section again after Back.
class CommitmentMatterLink extends ConsumerWidget {
  const CommitmentMatterLink({
    super.key,
    required this.matterId,
    required this.matterTitle,
    this.onClosed,
  });

  final String matterId;
  final String matterTitle;
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = matterTitle.trim().isEmpty ? 'Sprawa' : matterTitle.trim();
    return Tooltip(
      message: 'Otwórz sprawę',
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          minimumSize: const Size(0, 24),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          textStyle: Theme.of(context).textTheme.bodySmall,
        ),
        onPressed: () =>
            requestPage(ref, MatterPageRequest(matterId, onClosed: onClosed)),
        icon: const Icon(Icons.topic_outlined, size: 14),
        label: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// A row's line under its title: what the row says ([note], e.g. "zaległe",
/// in [noteColor]) and the matter's link after it.
class CommitmentSubtitle extends StatelessWidget {
  const CommitmentSubtitle({
    super.key,
    this.note,
    this.noteColor,
    this.matter,
  });

  final String? note;
  final Color? noteColor;
  final Widget? matter;

  /// Null when there is nothing to say, so the row keeps its single line.
  static Widget? maybe({String? note, Color? noteColor, Widget? matter}) {
    if ((note == null || note.isEmpty) && matter == null) return null;
    return CommitmentSubtitle(note: note, noteColor: noteColor, matter: matter);
  }

  @override
  Widget build(BuildContext context) {
    final n = note;
    return Row(
      children: [
        if (n != null && n.isNotEmpty)
          Text(n, style: TextStyle(color: noteColor)),
        if (n != null && n.isNotEmpty && matter != null)
          const SizedBox(width: 8),
        if (matter case final m?) Flexible(child: m),
      ],
    );
  }
}
