import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';

import 'package:desk_agent/core/matter_paths.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/common/progress.dart';

/// The matter a commitment belongs to, beside the commitment in Agenda and
/// Dziś (A23): its title as a link that opens the matter's page beside the
/// rail. [onClosed] reads the row's section again after Back. A mini
/// matter shows its path, "Prezenty › Prezent dla mamy" (A27), read from
/// [matterPathsProvider]; the title alone until it is read, or when it
/// cannot be.
class CommitmentMatterLink extends ConsumerWidget {
  const CommitmentMatterLink({
    super.key,
    required this.matterId,
    required this.matterTitle,
    this.onClosed,
    this.path,
    this.taskId,
    this.onOpen,
  });

  final String matterId;
  final String matterTitle;
  final VoidCallback? onClosed;

  /// The commitment beside the link: the matter opens with the cursor on it
  /// (A34 D3).
  final String? taskId;

  /// What a click does instead of opening the matter's page: a commitment
  /// opened from that page goes back to it (A34 D3).
  final VoidCallback? onOpen;

  /// The titles from the top-level matter down to this one, when the caller
  /// has them (Dziś's next step carries its path); else read from
  /// [matterPathsProvider].
  final List<String>? path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path =
        this.path ?? ref.watch(matterPathsProvider).valueOrNull?[matterId];
    final title = path != null && path.length > 1
        ? path.join(' › ')
        : matterTitle.trim().isEmpty
        ? 'Sprawa'
        : matterTitle.trim();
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
        onPressed:
            onOpen ??
            () => requestPage(
              ref,
              MatterPageRequest(matterId, taskId: taskId, onClosed: onClosed),
            ),
        icon: const Icon(Icons.topic_outlined, size: 14),
        label: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// The first line of a talk about the commitment [name] (A23): it names the
/// commitment, and the owner completes it with what they want (put it off,
/// split it, find something out) before sending.
String talkLine(String name) => 'O zadaniu „${name.trim()}”: ';

/// The first line of a talk that turns the task [name] into a mini matter
/// (A27): the matter's agent splits a task when asked to (personal-agent's
/// `split_task`, A26), opening a mini matter of the task's name with its
/// steps. The owner names the steps after the colon, or leaves them to the
/// agent.
String splitLine(String name) => 'Rozbij zadanie „${name.trim()}” na kroki: ';

/// "Porozmawiaj" on a commitment (A23; the exploration's 07 §2 point 1): a new
/// conversation beside the rail, in the commitment's matter when it has one
/// ([matterId]), else general ("Ogólna"), with [talkLine] in its field.
/// Nothing reaches personal-agent until the owner sends.
class TalkAboutButton extends ConsumerWidget {
  const TalkAboutButton({
    super.key,
    required this.name,
    this.matterId,
    this.matterTitle,
    this.onClosed,
  });

  final String name;
  final String? matterId;
  final String? matterTitle;
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: 'Porozmawiaj',
      icon: const Icon(Icons.forum_outlined),
      onPressed: () => requestPage(
        ref,
        TalkPageRequest(
          text: talkLine(name),
          matterId: matterId,
          matterTitle: matterTitle,
          onClosed: onClosed,
        ),
      ),
    );
  }
}

/// A row's line under its title: what the row says ([note], e.g. "zaległe",
/// in [noteColor]) and the matter's link after it; what [moved] lately under
/// them, beside the term and never instead of it.
class CommitmentSubtitle extends StatelessWidget {
  const CommitmentSubtitle({
    super.key,
    this.note,
    this.noteColor,
    this.matter,
    this.moved,
    this.mark,
    this.steps,
  });

  final String? note;
  final Color? noteColor;
  final Widget? matter;
  final Moved? moved;

  /// Its kind and importance ([NatureMark]), before the rest of the line.
  final Widget? mark;

  /// How far its steps are, "kroki 2 z 5", after the note.
  final String? steps;

  /// Null when there is nothing to say, so the row keeps its single line.
  static Widget? maybe({
    String? note,
    Color? noteColor,
    Widget? matter,
    Moved? moved,
    Widget? mark,
    String? steps,
  }) {
    if ((note == null || note.isEmpty) &&
        matter == null &&
        mark == null &&
        steps == null) {
      return moved == null ? null : MovedLine(moved);
    }
    return CommitmentSubtitle(
      note: note,
      noteColor: noteColor,
      matter: matter,
      moved: moved,
      mark: mark,
      steps: steps,
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = note;
    final row = Row(
      children: [
        if (mark case final k?) ...[Flexible(child: k), const SizedBox(width: 8)],
        if (n != null && n.isNotEmpty)
          Text(n, style: TextStyle(color: noteColor)),
        if (steps case final s?) ...[
          if (n != null && n.isNotEmpty) const SizedBox(width: 8),
          Text(s),
        ],
        if (((n != null && n.isNotEmpty) || steps != null) && matter != null)
          const SizedBox(width: 8),
        if (matter case final m?) Flexible(child: m),
      ],
    );
    final m = moved;
    if (m == null) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [row, MovedLine(m)],
    );
  }
}
