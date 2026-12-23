import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/meal_correction_dialog.dart';
import 'package:desk_agent/features/common/section_view.dart';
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
    // ⌘N "Inny posiłek" (a meal by name and kcal), ⌘R read again; ⌘L is the
    // field's own (A24 D3).
    return ShortcutScope(
      onNew: () => _logOther(context, ref),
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
              onPressed: () => _push(context, ref, const MenuScreen()),
              icon: const Icon(Icons.calendar_view_week_outlined, size: 18),
              label: const Text('Jadłospis'),
            ),
            TextButton.icon(
              key: const Key('diet-open-recipes'),
              onPressed: () => _push(context, ref, const RecipesScreen()),
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: const Text('Przepisy'),
            ),
            TextButton.icon(
              key: const Key('diet-open-target'),
              onPressed: () => _push(context, ref, const TargetScreen()),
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
Future<void> _push(BuildContext context, WidgetRef ref, Widget page) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => page));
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
      ..showSnackBar(SnackBar(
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
                        SnackBar(content: Text('Nie cofnięto: $e')));
                  }
                  dietChangedBy(container.invalidate);
                },
              ),
      ));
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
    BuildContext context, WidgetRef ref, Future<DietMeal?> Function() log) {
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
  await _logged(context, ref,
      () => ref.read(dietRepositoryProvider).eatOwnMeal(picked.id));
}

/// "Inny posiłek": a meal by name and kcal (the button, and ⌘N).
Future<void> _logOther(BuildContext context, WidgetRef ref) async {
  final meal = await showLogMeal(context);
  if (meal == null || !context.mounted) return;
  await _logged(context, ref, () async => meal);
}

class _DietBody extends ConsumerWidget {
  const _DietBody({required this.day});

  final DietDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final warnColor = switch (day.warning) {
      'over' => theme.colorScheme.error,
      'low' => theme.colorScheme.tertiary,
      _ => null,
    };
    final notEaten = [for (final p in day.planned) if (!p.eaten) p];

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(day.line,
                    key: const Key('diet-line'),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(color: warnColor)),
                const SizedBox(height: 4),
                Text(
                  _targetLine(day),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
                if (day.target == null)
                  TextButton(
                    key: const Key('diet-set-target'),
                    onPressed: () =>
                        _push(context, ref, const TargetScreen()),
                    child: const Text('Ustaw cel'),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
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
        ),
        if (day.meals.isNotEmpty)
          SectionCard(
            icon: Icons.restaurant_outlined,
            title: 'Zjedzone',
            children: [for (final m in day.meals) _MealRow(meal: m)],
          ),
        if (notEaten.isNotEmpty)
          SectionCard(
            icon: Icons.schedule,
            title: 'Zaplanowane',
            children: [for (final p in notEaten) _PlannedRow(entry: p)],
          ),
        if (day.meals.isEmpty && notEaten.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Center(
              child: Text('Nic jeszcze nie zapisane na dziś.',
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(color: theme.colorScheme.outline)),
            ),
          ),
      ],
    );
  }

  static String _targetLine(DietDay v) {
    final t = v.target;
    if (t == null) return 'Zjedzone ${v.eaten.kcal} kcal';
    return [
      'Cel: ${t.range} · zjedzone ${v.eaten.kcal} kcal',
      if (t.proteinMin != null)
        'białko ${(v.eaten.proteinG ?? 0).round()} z ${t.proteinMin} g',
    ].join(' · ');
  }
}

class _MealRow extends ConsumerWidget {
  const _MealRow({required this.meal});

  final DietMeal meal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListTile(
      key: Key('diet-meal-${meal.id}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.lunch_dining_outlined, size: 20),
      title: Text(meal.name),
      subtitle: meal.time.isEmpty ? null : Text(meal.time),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${meal.estimate.label} kcal',
              style: theme.textTheme.bodyMedium),
          const SizedBox(width: 4),
          Icon(Icons.edit_outlined, size: 16, color: theme.colorScheme.outline),
        ],
      ),
      onTap: () async {
        if (await showMealCorrection(context, meal)) dietChanged(ref);
      },
    );
  }
}

class _PlannedRow extends ConsumerWidget {
  const _PlannedRow({required this.entry});

  final DietMenuEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListTile(
      key: Key('diet-planned-${entry.id}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.radio_button_unchecked, size: 20),
      title: Text(entry.name),
      subtitle: Text('${slotLabel(entry.slot)} · ${entry.estimate.label} kcal',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline)),
      trailing: OutlinedButton(
        key: Key('diet-eat-${entry.id}'),
        onPressed: () => runDietWrite(context, ref, () async {
          await ref.read(dietRepositoryProvider).eatPlanned(entry.id);
          return 'Zapisane: ${entry.name}';
        }),
        child: const Text('Zjedzone'),
      ),
    );
  }
}
