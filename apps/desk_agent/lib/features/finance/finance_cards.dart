import 'package:flutter/material.dart';

import 'package:desk_agent/features/common/signals.dart';

/// The cards of Finanse and their grid, shared by its views.

/// Children in rows of equal width, as many as fit at [minWidth] each.
class FinanceGrid extends StatelessWidget {
  const FinanceGrid({
    super.key,
    required this.minWidth,
    required this.children,
  });

  final double minWidth;
  final List<Widget> children;

  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final width = minWidth * MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, box) {
        final n = ((box.maxWidth + _gap) / (width + _gap)).floor().clamp(
          1,
          children.isEmpty ? 1 : children.length,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i += n) ...[
              if (i > 0) const SizedBox(height: _gap),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var j = i; j < i + n; j++) ...[
                    if (j > i) const SizedBox(width: _gap),
                    Expanded(
                      child: j < children.length
                          ? children[j]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class FinanceCard extends StatelessWidget {
  const FinanceCard({
    super.key,
    required this.child,
    this.title,
    this.icon,
    this.count,
    this.about,
    this.trailing,
    this.margin = const EdgeInsets.only(bottom: 12),
  });

  final Widget child;
  final String? title;
  final IconData? icon;

  /// Beside the title, quieter.
  final int? count;
  final String? about;
  final EdgeInsets margin;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: margin,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            title!,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        if (count != null) ...[
                          const SizedBox(width: 8),
                          Text('$count', style: theme.textTheme.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            if (about != null) Text(about!, style: theme.textTheme.bodySmall),
            if (title != null || about != null) const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

/// The edge and the icon of a row by its direction: money in or a gain, money
/// out or a loss, neither.
Color directionColor(BuildContext context, double sign) => kindColor(
  context,
  sign > 0
      ? 'ongoing'
      : sign < 0
      ? 'deadline'
      : '',
);

/// The ink of an amount by its direction; null for neither.
Color? directionInk(BuildContext context, double sign) => toneColors(
  context,
  sign > 0
      ? SignalTone.moved
      : sign < 0
      ? SignalTone.overdue
      : SignalTone.none,
)?.ink;

/// The tone of a tile that says a gain or a loss.
SignalTone directionTone(double v) => switch ((v * 100).round()) {
  > 0 => SignalTone.moved,
  < 0 => SignalTone.overdue,
  _ => SignalTone.none,
};
