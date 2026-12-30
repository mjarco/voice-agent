import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/routine.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/agenda/routines/routines_providers.dart';
import 'package:desk_agent/features/common/section_view.dart';

/// The steps on a commitment's page (Z5): a click or Space ticks one and
/// takes the tick back, a step's recipe opens from its link or by Enter. All
/// of them ticked do not close the commitment (the owner's decision 2a). Of a
/// recurring routine they are the steps of [Routine.stepsFor], so the next
/// occurrence starts clean. Without ids (an older personal-agent) and on a
/// commitment that is over or paused they are only shown.
class RoutineSteps extends ConsumerWidget {
  const RoutineSteps({
    super.key,
    required this.routine,
    required this.live,
    this.onEdit,
  });

  /// E on a step (Z7 D1): the form, where the steps are edited.
  final VoidCallback? onEdit;

  final Routine routine;

  /// Not ended nor archived.
  final bool live;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = routine;
    final day = r.stepsFor;
    final canTick =
        live &&
        r.status == RoutineStatus.active &&
        (!r.isRecurring || day != null);
    // Taken now: the recipe's page may close after this page is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            'Kroki',
            if (r.isRecurring && day != null) 'na $day',
            if (r.steps.any((s) => s.id != null))
              '${r.steps.where((s) => s.done).length} z ${r.steps.length}',
          ].join(' · '),
          key: const Key('routine-steps-title'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        for (final (i, s) in r.steps.indexed)
          _StepRow(
            key: ValueKey(s.id ?? 'step $i'),
            index: i,
            step: s,
            onTick: canTick && s.id != null
                ? () => _tick(context, ref, s, day)
                : null,
            onEdit: onEdit,
            onRecipe: s.recipe == null
                ? null
                : () => requestPage(
                    ref,
                    RecipePageRequest(
                      s.recipe!.id,
                      onClosed: () =>
                          container.invalidate(routineDetailProvider(r.id)),
                    ),
                  ),
          ),
      ],
    );
  }

  Future<void> _tick(
    BuildContext context,
    WidgetRef ref,
    RoutineStep step,
    String? day,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref
          .read(routinesRepositoryProvider)
          .tickStep(
            routine.id,
            step.id!,
            done: !step.done,
            scheduledFor: routine.isRecurring ? day : null,
          );
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    }
    container.invalidate(routineDetailProvider(routine.id));
    // The row shows the tick before the next key, so Space pressed twice is
    // a tick and its taking back.
    try {
      await container.read(routineDetailProvider(routine.id).future);
    } on Object catch (_) {
      // The page shows why it could not be read.
    }
  }
}

class _StepRow extends StatefulWidget {
  const _StepRow({
    super.key,
    required this.index,
    required this.step,
    this.onTick,
    this.onRecipe,
    this.onEdit,
  });

  final int index;
  final RoutineStep step;
  final Future<void> Function()? onTick;
  final VoidCallback? onRecipe;
  final VoidCallback? onEdit;

  @override
  State<_StepRow> createState() => _StepRowState();
}

class _StepRowState extends State<_StepRow> {
  bool _busy = false;

  Future<void> _tick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onTick!();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.step;
    final tick = widget.onTick == null ? null : _tick;
    return KeyRow(
      index: widget.index,
      id: 'step-${s.id ?? widget.index}',
      onOpen: widget.onRecipe,
      onEdit: widget.onEdit,
      onDone: tick,
      child: RowTap(
        onTap: tick,
        child: ListTile(
          dense: true,
          leading: s.id == null
              ? const Icon(Icons.chevron_right)
              : Semantics(
                  checked: s.done,
                  child: Icon(
                    s.done ? Icons.check_box : Icons.check_box_outline_blank,
                    color: tick == null
                        ? theme.disabledColor
                        : s.done
                        ? theme.colorScheme.primary
                        : null,
                  ),
                ),
          title: Text(
            s.text,
            style: s.done
                ? TextStyle(
                    color: theme.colorScheme.outline,
                    decoration: TextDecoration.lineThrough,
                  )
                : null,
          ),
          trailing: s.recipe == null
              ? null
              : Tooltip(
                  message: 'Otwórz przepis',
                  child: TextButton.icon(
                    key: Key('step-recipe-${widget.index}'),
                    onPressed: widget.onRecipe,
                    icon: const Icon(Icons.menu_book_outlined, size: 16),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        s.recipe!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
