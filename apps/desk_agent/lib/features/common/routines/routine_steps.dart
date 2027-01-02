import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/routine.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/routines/routine_draft.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/diet/meal_dialogs.dart';
import 'package:desk_agent/features/common/mentionable.dart';

/// The steps on a commitment's page (Z5, edited in place since Z8 D2): the box
/// or Space ticks one and takes the tick back, a step's recipe opens from its
/// link or by Enter, its text is written in the row. All of them ticked do not
/// close the commitment (the owner's decision 2a of Z5). Of a recurring
/// routine they are the steps of [Routine.stepsFor], so the next occurrence
/// starts clean. Without ids (an older personal-agent) and on a commitment
/// that is over or paused they are not ticked; [draft] null only shows them.
class RoutineSteps extends ConsumerWidget {
  const RoutineSteps({
    super.key,
    required this.routine,
    required this.live,
    this.draft,
    required this.onChanged,
  });

  final Routine routine;

  /// Not ended nor archived.
  final bool live;

  /// The steps as the owner writes them; null when they are only shown.
  final RoutineDraft? draft;

  /// The draft changed.
  final VoidCallback onChanged;

  void _add() {
    final step = StepField();
    draft!.steps.add(step);
    onChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (draft!.steps.contains(step)) step.focus.requestFocus();
    });
  }

  /// Enter in the step [i] (Z7 D2): on to the next one; in the last one a
  /// new one, unless it is still empty.
  void _next(int i) {
    final steps = draft!.steps;
    if (i + 1 < steps.length) {
      steps[i + 1].focus.requestFocus();
    } else if (steps[i].text.text.trim().isNotEmpty) {
      _add();
    }
  }

  /// Tab in the step [i], down or up: past the last one, as anywhere else.
  /// The rows not under the list's cursor are out of Tab's own order.
  void _tab(int i, int delta) {
    final steps = draft!.steps;
    final to = i + delta;
    if (to >= 0 && to < steps.length) {
      steps[to].focus.requestFocus();
    } else {
      delta > 0 ? steps[i].focus.nextFocus() : steps[i].focus.previousFocus();
    }
  }

  void _remove(StepField step) {
    // Gone meanwhile, by a change made elsewhere.
    if (!draft!.steps.remove(step)) return;
    step.dispose();
    onChanged();
  }

  Future<void> _pickRecipe(BuildContext context, StepField step) async {
    final meal = await pickOwnMeal(context, title: 'Przepis do kroku');
    if (meal == null || !context.mounted || !draft!.steps.contains(step)) {
      return;
    }
    step
      ..recipeId = meal.id
      ..recipeName = meal.name;
    onChanged();
  }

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
    VoidCallback? opens(StepRecipe? recipe) => recipe == null
        ? null
        : () => requestPage(
            ref,
            RecipePageRequest(
              recipe.id,
              onClosed: () => container.invalidate(routineDetailProvider(r.id)),
            ),
          );
    Future<void> Function()? ticks(RoutineStep? s) =>
        canTick && s?.id != null ? () => _tick(context, ref, s!, day) : null;
    final stored = {for (final s in r.steps) ?s.id: s};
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
        if (draft case final d?) ...[
          for (final (i, f) in d.steps.indexed)
            _StepRow(
              // The field stays with its step when one above it goes.
              key: ObjectKey(f),
              index: i,
              id: f.id ?? 'new ${identityHashCode(f)}',
              done: stored[f.id]?.done,
              onTick: ticks(stored[f.id]),
              recipe: f.recipe,
              onRecipe: opens(f.recipe),
              onEdit: f.focus.requestFocus,
              text: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.tab): () =>
                      _tab(i, 1),
                  const SingleActivator(
                    LogicalKeyboardKey.tab,
                    shift: true,
                  ): () =>
                      _tab(i, -1),
                },
                child: Mentionable(
                  controller: f.text,
                  child: TextField(
                    key: Key('routine-step-$i'),
                    controller: f.text,
                    focusNode: f.focus,
                    selectAllOnFocus: false,
                    // Enter keeps the cursor for [_next].
                    onEditingComplete: () {},
                    onSubmitted: (_) => _next(i),
                    onChanged: (_) => onChanged(),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Krok ${i + 1}',
                      helperText: f.recipeId != null && f.recipeName == null
                          ? 'Przepisu już nie ma'
                          : null,
                    ),
                  ),
                ),
              ),
              menu: PopupMenuButton<VoidCallback>(
                key: Key('routine-step-menu-$i'),
                tooltip: 'Zmień krok',
                onSelected: (run) => run(),
                itemBuilder: (_) => [
                  if (f.recipeId == null)
                    PopupMenuItem(
                      value: () => _pickRecipe(context, f),
                      child: const Text('Połącz z przepisem'),
                    )
                  else
                    PopupMenuItem(
                      value: () {
                        f.unlink();
                        onChanged();
                      },
                      child: const Text('Odłącz przepis'),
                    ),
                  PopupMenuItem(
                    value: () => _remove(f),
                    child: const Text('Usuń krok'),
                  ),
                ],
              ),
            ),
          TextButton.icon(
            key: const Key('routine-add-step'),
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Dodaj krok'),
          ),
        ] else
          for (final (i, s) in r.steps.indexed)
            _StepRow(
              key: ValueKey(s.id ?? 'step $i'),
              index: i,
              id: s.id ?? '$i',
              done: s.id == null ? null : s.done,
              recipe: s.recipe,
              onRecipe: opens(s.recipe),
              text: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(s.text),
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
    required this.id,
    required this.text,
    this.done,
    this.onTick,
    this.recipe,
    this.onRecipe,
    this.onEdit,
    this.menu,
  });

  final int index;
  final String id;
  final Widget text;

  /// Ticked or not; null when it cannot say (not stored yet, or from an
  /// older personal-agent).
  final bool? done;
  final Future<void> Function()? onTick;
  final StepRecipe? recipe;
  final VoidCallback? onRecipe;

  /// E on the row (Z7 D1): the cursor to its text.
  final VoidCallback? onEdit;
  final Widget? menu;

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
    final w = widget;
    final tick = w.onTick == null ? null : _tick;
    return KeyRow(
      index: w.index,
      id: 'step-${w.id}',
      onOpen: w.onRecipe,
      onEdit: w.onEdit,
      onDone: tick,
      child: Row(
        children: [
          if (w.done case final done?)
            Checkbox(
              key: Key('step-tick-${w.index}'),
              value: done,
              onChanged: tick == null ? null : (_) => tick(),
            )
          else
            const SizedBox(width: 40, child: Icon(Icons.chevron_right)),
          Expanded(
            // The text says it too, not only the box.
            child: Opacity(opacity: w.done == true ? 0.6 : 1, child: w.text),
          ),
          if (w.recipe case final recipe?)
            Tooltip(
              message: 'Otwórz przepis',
              child: TextButton.icon(
                key: Key('step-recipe-${w.index}'),
                onPressed: w.onRecipe,
                icon: const Icon(Icons.menu_book_outlined, size: 16),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    recipe.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ?w.menu,
        ],
      ),
    );
  }
}
