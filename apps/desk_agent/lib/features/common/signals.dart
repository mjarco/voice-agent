import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';

import 'package:desk_agent/core/panel_sizes.dart';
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
    this.titleLines,
    this.kind = '',
    this.color,
    this.icon,
    this.subtitle,
    this.trailing,
    this.when = '',
    this.whenColor,
    this.late = Lateness.none,
    this.steps,
    this.busy = false,
    this.actions = const [],
    this.onTap,
  });

  final String title;

  /// The most lines of [title], in a row of a set height; null for all.
  final int? titleLines;

  /// PA's word for the kind (`deadline`, `errand`, `idea`, `ongoing`).
  final String kind;

  /// In place of the kind's colour, for a row that is no task.
  final Color? color;

  /// In place of the kind's icon.
  final IconData? icon;
  final Widget? subtitle;

  /// Before the end of the row, always seen (a category, a small line).
  final Widget? trailing;

  /// The time, the day or the amount, at the end of the row.
  final String when;
  final Color? whenColor;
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
    final color = widget.color ?? kindColor(context, widget.kind);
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
                  if (widget.trailing case final trailing?) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                      child: trailing,
                    ),
                  ],
                  if (widget.when.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * 0.4),
                      child: WhenMark(
                        widget.when,
                        late: widget.late,
                        color: widget.whenColor,
                      ),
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
          maxLines: widget.titleLines,
          overflow: widget.titleLines == null ? null : TextOverflow.ellipsis,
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
  const WhenMark(this.text, {super.key, this.late = Lateness.none, this.color});

  final String text;
  final Lateness late;

  /// Of the text, while it is not late.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone = toneColors(context, lateTone(late));
    final label = Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.end,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontWeight: FontWeight.w600, color: tone?.ink ?? color),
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
              backgroundColor: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest,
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
                  message: '$label: $value',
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

/// A word on its own ground: a status, a category, a count.
class SignalChip extends StatelessWidget {
  const SignalChip(
    this.text, {
    super.key,
    this.icon,
    this.tone = SignalTone.none,
  });

  final String text;
  final IconData? icon;
  final SignalTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = toneColors(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: colors?.fill ?? theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: colors?.ink),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: colors?.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// The present hour across a day's rows.
class NowLine extends StatelessWidget {
  const NowLine(this.now, {super.key});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String two(int n) => n.toString().padLeft(2, '0');
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 8),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.primary, width: 2)),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
        ),
        child: Text(
          'teraz ${two(now.hour)}:${two(now.minute)}',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: scheme.onPrimary, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// The minutes of "15:00"; null for no hour ("cały dzień").
int? minutesOf(String time) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(time);
  return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
}

/// Where the line of [now] stands among rows of these [minutes]: before the
/// first still to come, after the last hour when all passed; null for rows of
/// no hours.
int? nowPlace(List<int?> minutes, DateTime now) {
  if (!minutes.any((h) => h != null)) return null;
  final minute = now.hour * 60 + now.minute;
  final at = minutes.indexWhere((h) => h != null && h >= minute);
  return at >= 0 ? at : minutes.lastIndexWhere((h) => h != null) + 1;
}

/// A group's name over its rows, with a quiet word beside it (a count, a
/// day's sum).
class GroupHeading extends StatelessWidget {
  const GroupHeading(this.title, {super.key, this.line = '', this.icon});

  final String title;
  final String line;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 8),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: quiet),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(color: quiet),
            ),
          ),
          if (line.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(line, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// A card with a coloured edge on top: the open thing beside its list.
class SignalCard extends StatelessWidget {
  const SignalCard({
    super.key,
    required this.color,
    required this.child,
    this.margin = const EdgeInsets.only(bottom: 12),
    this.padding = const EdgeInsets.all(14),
  });

  final Color color;
  final Widget child;
  final EdgeInsets margin;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Card(
    margin: margin,
    clipBehavior: Clip.antiAlias,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: color, width: 4)),
      ),
      child: Padding(
        padding: padding.copyWith(top: padding.top + 4),
        child: child,
      ),
    ),
  );
}

/// Tiles of one height, grown with the text: four in a row, two in a narrow
/// page.
class SignalTiles extends StatelessWidget {
  const SignalTiles({super.key, required this.tiles, this.gap = 12});

  final List<Widget> tiles;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth < 760 ? 2 : tiles.length;
      // Two lines of text and the edges.
      final height = 20 + MediaQuery.textScalerOf(context).scale(44);
      return Column(
        children: [
          for (var i = 0; i < tiles.length; i += columns)
            Padding(
              padding: EdgeInsets.only(bottom: gap),
              child: SizedBox(
                height: height,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var k = i; k < i + columns; k++) ...[
                      if (k > i) SizedBox(width: gap),
                      Expanded(
                        child: k < tiles.length
                            ? tiles[k]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// A page's two columns that scroll as one; in a narrow window one under the
/// other.
class SignalColumns extends ConsumerStatefulWidget {
  const SignalColumns({
    super.key,
    this.name,
    required this.left,
    required this.right,
    this.top = const [],
    this.leftFlex = 17,
    this.rightFlex = 10,
    this.padding = const EdgeInsets.fromLTRB(24, 16, 24, 24),
  });

  /// The page's name in [panelSizesProvider]: the edge between its columns is
  /// dragged and stays (Z16). Null: the columns have their set shares.
  final String? name;

  /// Over both columns (tiles).
  final List<Widget> top;
  final List<Widget> left;
  final List<Widget> right;
  final int leftFlex;
  final int rightFlex;
  final EdgeInsets padding;

  /// The narrowest page of two columns.
  static const double twoFrom = 900;

  @override
  ConsumerState<SignalColumns> createState() => _SignalColumnsState();
}

class _SignalColumnsState extends ConsumerState<SignalColumns> {
  /// Each column moves whole between the two layouts, with what is typed or
  /// open in it.
  final _left = GlobalKey();
  final _right = GlobalKey();

  @override
  Widget build(BuildContext context) {
    Widget column(List<Widget> children, [Key? key]) => Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    final left = column(widget.left, _left);
    final right = column(widget.right, _right);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: widget.padding,
        child: column([
          ...widget.top,
          if (box.maxWidth < SignalColumns.twoFrom) ...[
            left,
            right,
          ] else
            _two(box.maxWidth - widget.padding.horizontal, left, right),
        ]),
      ),
    );
  }

  Widget _two(double width, Widget left, Widget right) {
    const gap = ResizeHandle.thickness;
    final flex = widget.leftFlex / (widget.leftFlex + widget.rightFlex);
    final name = widget.name == null ? null : 'columns.${widget.name}';
    final room = width - gap;
    final share = name == null
        ? flex
        : columnShare(ref, name, initial: flex, width: room);
    // The edge is as tall as the columns, which scroll with the page.
    return Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: room * share, child: left),
            const SizedBox(width: gap),
            Expanded(child: right),
          ],
        ),
        if (name != null)
          Positioned(
            left: room * share,
            top: 0,
            bottom: 0,
            child: ColumnHandle(name: name, share: share, width: room),
          ),
      ],
    );
  }
}
