import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/meal_correction_dialog.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/diet/diet_field.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/meal_dialogs.dart';
import 'package:desk_agent/features/diet/menu_screen.dart';
import 'package:desk_agent/features/diet/recipes_screen.dart';
import 'package:desk_agent/features/diet/target_screen.dart';

/// Jedzenie — the owner's diet today, read from personal-agent and written
/// in place (A13 D1). At the top a field to the diet agent, its reply under
/// it (A19). Zjedzone on a planned meal, Z własnych (an own meal
/// eaten now), Inny posiłek (name and kcal, the web's form), and a click on
/// an eaten meal opens its correction, with Usuń. Jadłospis, Przepisy and Cel
/// are pages pushed from the header (D3–D5).
class DietScreen extends ConsumerWidget {
  const DietScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final day = ref.watch(dietDayProvider);
    // ⌘N "Dodaj posiłek": an own meal by search, or another by name (A30);
    // ⌘R read again; ⌘L is the field's own (A24 D3).
    return ShortcutScope(
      onNew: () => _addMeal(context, ref),
      newLabel: 'Dodaj posiłek (własny albo inny)',
      onRefresh: () => dietChanged(ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Jedzenie',
            onRefresh: () => dietChanged(ref),
            busy: day.isLoading,
            actions: [
              TextButton.icon(
                key: const Key('diet-open-menu'),
                onPressed: () => _push(
                  context,
                  ref,
                  const MenuPageRequest(),
                  const MenuScreen(),
                ),
                icon: const Icon(Icons.calendar_view_week_outlined, size: 18),
                label: const Text('Jadłospis'),
              ),
              TextButton.icon(
                key: const Key('diet-open-recipes'),
                onPressed: () => _push(
                  context,
                  ref,
                  const RecipesPageRequest(),
                  const RecipesScreen(),
                ),
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('Przepisy'),
              ),
              TextButton.icon(
                key: const Key('diet-open-target'),
                onPressed: () => _push(
                  context,
                  ref,
                  const TargetPageRequest(),
                  const TargetScreen(),
                ),
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Cel'),
              ),
            ],
          ),
          const Divider(height: 1),
          // Above the day, so it stays while the day is read or fails.
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: DietField(),
          ),
          Expanded(
            child: day.when(
              // Keeps what it shows while it reads again (a change notice, ⌘R).
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => SectionError(
                message: '$e',
                onRetry: () => ref.invalidate(dietDayProvider),
              ),
              data: (d) => _DietBody(day: d),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pushes one of the diet's pages beside the rail; the day is read again when
/// it closes.
Future<void> _push(
  BuildContext context,
  WidgetRef ref,
  PageRequest request,
  Widget page,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await pushDeskPage<void>(context, request, (_) => page);
  dietChangedBy(container.invalidate);
}

/// Runs a diet write, says what it did (or why not) and reads the diet again.
/// [undoFor], when it gives an undo, offers it in the message as Cofnij; the
/// message outlives the page, so it reads again through the container. True
/// when the write went through.
Future<bool> runDietWrite(
  BuildContext context,
  WidgetRef ref,
  Future<String> Function() write, {
  Future<void> Function()? Function(String said)? undoFor,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final said = await write();
    final undo = undoFor?.call(said);
    messenger
      ?..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(said),
          duration: Duration(seconds: undo == null ? 4 : 10),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: 'Cofnij',
                  onPressed: () async {
                    try {
                      await undo();
                    } on Object catch (e) {
                      messenger.showSnackBar(
                        SnackBar(content: Text('Nie cofnięto: $e')),
                      );
                    }
                    dietChangedBy(container.invalidate);
                  },
                ),
        ),
      );
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    dietChangedBy(container.invalidate);
    return false;
  }
  dietChangedBy(container.invalidate);
  return true;
}

/// A meal logged now, with Cofnij that removes it.
Future<bool> _logged(
  BuildContext context,
  WidgetRef ref,
  Future<DietMeal?> Function() log,
) {
  DietMeal? made;
  return runDietWrite(
    context,
    ref,
    () async {
      made = await log();
      final m = made;
      return m == null ? '' : 'Zapisane: ${m.name} · ${m.estimate.label} kcal';
    },
    undoFor: (_) {
      final m = made;
      if (m == null) return null;
      final repo = ref.read(dietRepositoryProvider);
      return () => repo.removeMeal(m.id);
    },
  );
}

Future<void> _eatOwn(BuildContext context, WidgetRef ref) async {
  final picked = await pickOwnMeal(context);
  if (picked == null || !context.mounted) return;
  await _logged(
    context,
    ref,
    () => ref.read(dietRepositoryProvider).eatOwnMeal(picked.id),
  );
}

/// "Dodaj posiłek" (⌘N, A30): an own meal picked by search is eaten now,
/// with Cofnij; "Inny: ‹tekst›" opens the name-and-kcal form with the name.
Future<void> _addMeal(BuildContext context, WidgetRef ref) async {
  final picked = await pickMealToAdd(context);
  if (picked == null || !context.mounted) return;
  final own = picked.own;
  if (own != null) {
    await _logged(
      context,
      ref,
      () => ref.read(dietRepositoryProvider).eatOwnMeal(own.id),
    );
    return;
  }
  final meal = await showLogMeal(context, name: picked.other ?? '');
  if (meal == null || !context.mounted) return;
  await _logged(context, ref, () async => meal);
}

/// "Inny posiłek": a meal by name and kcal (the button).
Future<void> _logOther(BuildContext context, WidgetRef ref) async {
  final meal = await showLogMeal(context);
  if (meal == null || !context.mounted) return;
  await _logged(context, ref, () async => meal);
}

/// The correction of [meal], by Enter or E on its row.
Future<void> _correctMeal(BuildContext context, DietMeal meal) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (await showMealCorrection(context, meal)) {
    dietChangedBy(container.invalidate);
  }
}

/// ⌘⌫ on an eaten meal: removed, with Cofnij that logs it again with the
/// same name, estimate and time (a new meal: PA has no "un-remove"; a meal
/// eaten from a plan comes back as a meal of its own, and the plan stays
/// open) (A24 D4).
Future<bool> _removeMealByKey(
  BuildContext context,
  WidgetRef ref,
  DietMeal meal,
) {
  final repo = ref.read(dietRepositoryProvider);
  return runDietWrite(
    context,
    ref,
    () async {
      await repo.removeMeal(meal.id);
      return 'Usunięte: ${meal.name}';
    },
    undoFor: (_) => () async {
      final again = await repo.logMeal(
        name: meal.name,
        kcal: meal.estimate.kcal,
        time: meal.time.isEmpty ? null : meal.time,
      );
      await repo.editMeal(
        again.id,
        low: meal.estimate.low,
        high: meal.estimate.high,
        proteinG: meal.estimate.proteinG,
        day: meal.day,
      );
    },
  );
}

/// Space on a planned meal: eaten, as its button does, with Cofnij that
/// removes the meal logged for it (PA then shows the plan again) (A24 D4).
/// The meal is the one of the day not there before.
Future<bool> _eatPlannedByKey(
  BuildContext context,
  WidgetRef ref,
  DietMenuEntry entry,
  Set<String> mealsBefore,
) {
  final repo = ref.read(dietRepositoryProvider);
  String? made;
  return runDietWrite(
    context,
    ref,
    () async {
      await repo.eatPlanned(entry.id);
      final day = await repo.day(entry.day);
      made = day.meals
          .where((m) => !mealsBefore.contains(m.id))
          .firstOrNull
          ?.id;
      return 'Zapisane: ${entry.name}';
    },
    undoFor: (_) {
      final id = made;
      return id == null ? null : () => repo.removeMeal(id);
    },
  );
}

/// The day in two columns (Z13): what was eaten over what is planned, the
/// present hour between them; what is left and tomorrow's menu beside. In a
/// narrow window what is left comes first, as the number read most.
class _DietBody extends StatelessWidget {
  const _DietBody({required this.day});

  final DietDay day;

  @override
  Widget build(BuildContext context) {
    final left = _LeftCard(day: day);
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < SignalColumns.twoFrom;
        return SignalColumns(
          top: [if (narrow) left],
          left: [_MealsCard(day: day)],
          right: [if (!narrow) left, const _TomorrowCard()],
        );
      },
    );
  }
}

class _MealsCard extends ConsumerStatefulWidget {
  const _MealsCard({required this.day});

  final DietDay day;

  @override
  ConsumerState<_MealsCard> createState() => _MealsCardState();
}

class _MealsCardState extends ConsumerState<_MealsCard> {
  /// Moves the line of the present hour.
  late final Timer _minute;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _minute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final day = widget.day;
    final notEaten = [
      for (final p in day.planned)
        if (!p.eaten) p,
    ];
    return SectionCard(
      icon: Icons.restaurant_outlined,
      title: 'Dziś',
      children: [
        const SizedBox(height: 8),
        // The list keys (A24 D4): Enter corrects, ⌘⌫ removes.
        for (final (i, m) in day.meals.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: KeyRow(
              index: i,
              id: 'meal-${m.id}',
              onOpen: () => _correctMeal(context, m),
              onEdit: () => _correctMeal(context, m),
              onDelete: () => _removeMealByKey(context, ref, m),
              child: _MealRow(meal: m),
            ),
          ),
        // A plan has a mealtime, no hour: all of it stands after now.
        if (day.meals.isNotEmpty && notEaten.isNotEmpty)
          NowLine(ref.watch(dietClockProvider)(), key: const Key('diet-now')),
        // Space: eaten, with Cofnij (A24 D4).
        for (final (i, p) in notEaten.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: KeyRow(
              index: day.meals.length + i,
              id: 'plan-${p.id}',
              onDone: () => _eatPlannedByKey(context, ref, p, {
                for (final m in day.meals) m.id,
              }),
              child: _PlannedRow(entry: p),
            ),
          ),
        if (day.meals.isEmpty && notEaten.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Nic jeszcze nie zapisane na dziś.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              key: const Key('diet-eat-own'),
              onPressed: () => _eatOwn(context, ref),
              icon: const Icon(Icons.restaurant_menu, size: 18),
              label: const Text('Z własnych'),
            ),
            OutlinedButton.icon(
              key: const Key('diet-log-other'),
              onPressed: () => _logOther(context, ref),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Inny posiłek'),
            ),
          ],
        ),
      ],
    );
  }
}

/// What is left to eat today, with bars of the calories and the protein.
class _LeftCard extends ConsumerWidget {
  const _LeftCard({required this.day});

  final DietDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final target = day.target;
    final left = day.leftKcal;
    final protein = target?.proteinMin;
    final eatenProtein = (day.eaten.proteinG ?? 0).round();
    final ink = toneColors(context, switch (day.warning) {
      'over' => SignalTone.overdue,
      'low' => SignalTone.late,
      _ => SignalTone.moved,
    })!.ink;
    Widget bar(num part, num whole, Color color) => ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(
          value: whole <= 0 ? 0 : (part / whole).clamp(0, 1).toDouble(),
          minHeight: 7,
          borderRadius: BorderRadius.circular(4),
          color: color,
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
        ),
      ),
    );
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SectionCard(
      icon: Icons.donut_large_outlined,
      title: left != null && left < 0 ? 'Ponad cel' : 'Zostało',
      children: [
        const SizedBox(height: 4),
        if (target == null || left == null) ...[
          Text(day.line, key: const Key('diet-line')),
          Text('Zjedzone ${day.eaten.kcal} kcal', style: quiet),
          if (target == null)
            TextButton(
              key: const Key('diet-set-target'),
              onPressed: () => _push(
                context,
                ref,
                const TargetPageRequest(),
                const TargetScreen(),
              ),
              child: const Text('Ustaw cel'),
            ),
        ] else ...[
          Semantics(
            label: day.line,
            excludeSemantics: true,
            child: Text.rich(
              key: const Key('diet-line'),
              TextSpan(
                children: [
                  TextSpan(
                    text: '${left.abs()}',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(
                    text: day.warning == 'low'
                        ? ' kcal, mniej niż zapas'
                        : ' kcal',
                  ),
                ],
              ),
            ),
          ),
          bar(day.eaten.kcal, target.kcalMax, ink),
          Text(
            'Cel: ${target.range} · zjedzone ${day.eaten.kcal} kcal',
            style: quiet,
          ),
          if (protein != null) ...[
            const SizedBox(height: 10),
            Text('Białko $eatenProtein z $protein g'),
            bar(eatenProtein, protein, theme.colorScheme.primary),
          ],
        ],
      ],
    );
  }
}

/// Tomorrow's meals from the menu; a click opens the whole of it. Nothing
/// while it is read or when it cannot be.
class _TomorrowCard extends ConsumerWidget {
  const _TomorrowCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(dietMenuProvider).valueOrNull;
    if (entries == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final n = ref.watch(dietClockProvider)();
    final key = dayKey(DateTime(n.year, n.month, n.day + 1));
    final mine = [
      for (final e in entries)
        if (e.day == key) e,
    ]..sort((a, b) => slotOrder(a.slot).compareTo(slotOrder(b.slot)));
    return SectionCard(
      key: const Key('diet-tomorrow'),
      icon: Icons.calendar_view_week_outlined,
      title: 'Jutro',
      line: mine.isEmpty ? 'Jeszcze nic w jadłospisie.' : '',
      onOpen: () =>
          _push(context, ref, const MenuPageRequest(), const MenuScreen()),
      children: [
        for (final e in mine)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.name, style: theme.textTheme.bodyLarge),
                Text(
                  '${slotLabel(e.slot).toLowerCase()} · ${e.estimate.kcal} kcal',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MealRow extends ConsumerWidget {
  const _MealRow({required this.meal});

  final DietMeal meal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> correct() async {
      if (await showMealCorrection(context, meal)) dietChanged(ref);
    }

    return SignalRow(
      key: Key('diet-meal-${meal.id}'),
      color: kindColor(context, 'ongoing'),
      icon: Icons.lunch_dining_outlined,
      title: meal.name,
      subtitle: Text(
        meal.time.isEmpty ? 'zjedzone' : 'zjedzone · ${meal.time}',
      ),
      when: '${meal.estimate.label} kcal',
      actions: [
        IconButton(
          key: Key('diet-correct-${meal.id}'),
          tooltip: 'Popraw (E)',
          onPressed: correct,
          icon: const Icon(Icons.edit_outlined),
        ),
      ],
      onTap: correct,
    );
  }
}

/// The icon of a mealtime.
IconData _slotIcon(String slot) => switch (slot) {
  'breakfast' => Icons.wb_twilight,
  'second_breakfast' => Icons.bakery_dining_outlined,
  'lunch' => Icons.soup_kitchen_outlined,
  'snack' => Icons.cookie_outlined,
  'dinner' => Icons.dinner_dining_outlined,
  _ => Icons.restaurant_outlined,
};

class _PlannedRow extends ConsumerWidget {
  const _PlannedRow({required this.entry});

  final DietMenuEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SignalRow(
      key: Key('diet-planned-${entry.id}'),
      icon: _slotIcon(entry.slot),
      title: entry.name,
      subtitle: Text('zaplanowane · ${slotLabel(entry.slot).toLowerCase()}'),
      trailing: TextButton.icon(
        key: Key('diet-eat-${entry.id}'),
        onPressed: () => runDietWrite(context, ref, () async {
          await ref.read(dietRepositoryProvider).eatPlanned(entry.id);
          return 'Zapisane: ${entry.name}';
        }),
        icon: const Icon(Icons.check, size: 18),
        label: const Text('Zjedzone'),
      ),
      when: '${entry.estimate.label} kcal',
    );
  }
}
