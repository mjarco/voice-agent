import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/progress.dart';

// The look with signals (Z13): each kind of task has its colour and icon, and
// what is late, waits for somebody or moved is seen from afar.

bool _dark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// The colour of a kind; grey while PA knows none.
Color kindColor(BuildContext context, String kind) {
  final dark = _dark(context);
  return switch (kind) {
    'deadline' => dark ? const Color(0xFFFF9D8A) : const Color(0xFFC4452C),
    'errand' => dark ? const Color(0xFF8AB8FF) : const Color(0xFF2F6FD0),
    'idea' => dark ? const Color(0xFFE2C15A) : const Color(0xFF8F7000),
    'ongoing' => dark ? const Color(0xFF7FD6C2) : const Color(0xFF0F7F6B),
    _ => Theme.of(context).colorScheme.outline,
  };
}

IconData kindIcon(String kind) => switch (kind) {
  'deadline' => Icons.flag_outlined,
  'errand' => Icons.shopping_cart_outlined,
  'idea' => Icons.lightbulb_outline,
  'ongoing' => Icons.repeat,
  _ => Icons.check_circle_outline,
};

/// What a tile or a card says by its colour.
enum SignalTone { none, waiting, moved, late, overdue }

/// The text and the ground of [tone]; null for none.
({Color ink, Color fill})? toneColors(BuildContext context, SignalTone tone) {
  final dark = _dark(context);
  return switch (tone) {
    SignalTone.none => null,
    SignalTone.waiting =>
      dark
          ? (ink: const Color(0xFFFFC266), fill: const Color(0xFF42310F))
          : (ink: const Color(0xFF7A4F00), fill: const Color(0xFFFFE7BF)),
    SignalTone.moved => (
      ink: movedColor(context),
      fill: dark ? const Color(0xFF17351F) : const Color(0xFFD3F2DA),
    ),
    SignalTone.late => (
      ink: lateColor(context, Lateness.orange)!,
      fill: dark ? const Color(0xFF46300E) : const Color(0xFFFFE3C2),
    ),
    SignalTone.overdue => (
      ink: dark ? const Color(0xFFFFB4AB) : const Color(0xFFBA1A1A),
      fill: dark ? const Color(0xFF4A1F1C) : const Color(0xFFFFDAD6),
    ),
  };
}

/// The tone of a passed date: a deadline's is red, another's orange.
SignalTone lateTone(Lateness late) => switch (late) {
  Lateness.none => SignalTone.none,
  Lateness.orange => SignalTone.late,
  Lateness.red || Lateness.plain => SignalTone.overdue,
};

/// A task's or a meeting's row: the colour of its kind on the edge, the icon,
/// the name with a line under it, and its time at the end. The buttons show on
/// the row under the pointer or the cursor, over the end of the words, so
/// nothing moves.
class SignalRow extends StatefulWidget {
  const SignalRow({
    super.key,
    required this.title,
    this.kind = '',
    this.icon,
    this.subtitle,
    this.when = '',
    this.late = Lateness.none,
    this.steps,
    this.busy = false,
    this.actions = const [],
    this.onTap,
  });

  final String title;

  /// PA's word for the kind (`deadline`, `errand`, `idea`, `ongoing`).
  final String kind;

  /// In place of the kind's icon.
  final IconData? icon;
  final Widget? subtitle;

  /// The time or the day, at the end of the row.
  final String when;
  final Lateness late;
  final ({int done, int total})? steps;

  /// A word on the row is on its way: a spinner in place of the buttons.
  final bool busy;
  final List<Widget> actions;
  final VoidCallback? onTap;

  @override
  State<SignalRow> createState() => _SignalRowState();
}

class _SignalRowState extends State<SignalRow> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final color = kindColor(context, widget.kind);
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: const BorderRadius.horizontal(
        left: Radius.circular(4),
        right: Radius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: InkWell(
          onTap: widget.onTap,
          // The keys reach the row by the list; Tab goes to its buttons.
          canRequestFocus: false,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  Icon(
                    widget.icon ?? kindIcon(widget.kind),
                    size: 20,
                    color: color,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    // The buttons lie over the end of the words, which keep
                    // the row's width while nobody points at it.
                    child: Stack(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 40,
                            minWidth: double.infinity,
                          ),
                          child: _words(context, color),
                        ),
                        if (widget.busy || widget.actions.isNotEmpty)
                          Positioned.fill(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: _buttons(context, color),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.when.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                      child: WhenMark(widget.when, late: widget.late),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, Color color) {
    final theme = Theme.of(context);
    final steps = widget.steps;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.title,
          style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15),
        ),
        if (widget.subtitle != null || steps != null)
          DefaultTextStyle.merge(
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            // The steps here leave the name its width.
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ?widget.subtitle,
                if (steps != null) StepsMark(steps, color: color),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buttons(BuildContext context, Color color) {
    if (widget.busy) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return AnimatedOpacity(
      opacity: _over || KeyRow.isCurrent(context) ? 1 : 0,
      duration: const Duration(milliseconds: 100),
      alwaysIncludeSemantics: true,
      child: DecoratedBox(
        // Opaque: a long name ends under the buttons.
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            color.withValues(alpha: 0.12),
            scheme.surfaceContainerLow,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: IconButtonTheme(
          data: IconButtonThemeData(
            style: IconButton.styleFrom(
              visualDensity: VisualDensity.compact,
              iconSize: 20,
            ),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: widget.actions),
        ),
      ),
    );
  }
}

/// A time or a day; a passed one on its colour's ground.
class WhenMark extends StatelessWidget {
  const WhenMark(this.text, {super.key, this.late = Lateness.none});

  final String text;
  final Lateness late;

  @override
  Widget build(BuildContext context) {
    final tone = toneColors(context, lateTone(late));
    final label = Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.end,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w600,
        color: tone?.ink,
      ),
    );
    if (tone == null) return label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: tone.fill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: label,
    );
  }
}

/// How far the steps are: a small bar and "1 z 4".
class StepsMark extends StatelessWidget {
  const StepsMark(this.steps, {super.key, required this.color});

  final ({int done, int total}) steps;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (steps.total <= 0) return const SizedBox.shrink();
    return Semantics(
      label: 'kroki ${steps.done} z ${steps.total}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 48,
            child: LinearProgressIndicator(
              value: steps.done / steps.total,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              color: color,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${steps.done} z ${steps.total}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// "Zaległe" with the count, over the late rows, which stand under the
/// current ones.
class LateHeading extends StatelessWidget {
  const LateHeading(this.count, {super.key, required this.late});

  final int count;

  /// The gravest of the rows below.
  final Lateness late;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = toneColors(context, lateTone(late))?.ink;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 8),
      child: Row(
        children: [
          Icon(Icons.warning_amber, size: 20, color: ink),
          const SizedBox(width: 8),
          Text(
            'Zaległe',
            style: theme.textTheme.titleSmall?.copyWith(color: ink),
          ),
          const SizedBox(width: 8),
          Text('$count', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// The gravest lateness of [all].
Lateness gravest(Iterable<Lateness> all) => all.fold(
  Lateness.none,
  (a, b) => lateTone(b).index > lateTone(a).index ? b : a,
);

/// One fact of a matter, in a tile at the top of its page.
class SignalTile extends StatelessWidget {
  const SignalTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.tone = SignalTone.none,
    this.action,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final SignalTone tone;
  final Widget? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = toneColors(context, tone);
    return Card(
      margin: EdgeInsets.zero,
      color: colors?.fill,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        canRequestFocus: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(
            children: [
              Icon(icon, size: 20, color: colors?.ink),
              const SizedBox(width: 12),
              Expanded(
                child: Tooltip(
                  message: value,
                  waitDuration: const Duration(milliseconds: 600),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color:
                              colors?.ink ?? theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors?.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (action case final a?) a else const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whether the fold [String] is open; as the owner left it, until the app
/// is closed.
final foldOpenProvider = StateProvider.family<bool, String>((_, _) => false);

/// A line that opens and closes what is under it, by a click or Enter.
class FoldRow extends ConsumerWidget {
  const FoldRow({
    super.key,
    required this.fold,
    required this.index,
    required this.icon,
    required this.title,
    this.line = '',
  });

  /// Its name in [foldOpenProvider].
  final String fold;

  /// The row's place for the list keys.
  final int index;
  final IconData icon;
  final String title;
  final String line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(foldOpenProvider(fold));
    void toggle() => ref.read(foldOpenProvider(fold).notifier).state = !open;
    return KeyRow(
      index: index,
      id: 'fold-$fold',
      onOpen: toggle,
      child: Semantics(
        expanded: open,
        child: InkWell(
          key: Key('fold-$fold'),
          onTap: toggle,
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (line.isNotEmpty)
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                Icon(
                  open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_right,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
