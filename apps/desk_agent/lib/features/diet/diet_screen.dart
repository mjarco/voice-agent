import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';

/// Jedzenie — the owner's diet today, read from personal-agent: what was eaten,
/// what's planned, and how it sits against the target. Read-only in this slice
/// (A3 D10); logging a meal comes later.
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Jedzenie',
          onRefresh: () => ref.invalidate(dietDayProvider),
          busy: day.isLoading,
        ),
        const Divider(height: 1),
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
    );
  }
}

class _DietBody extends StatelessWidget {
  const _DietBody({required this.day});

  final DietDay day;

  @override
  Widget build(BuildContext context) {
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
                    style: theme.textTheme.titleMedium
                        ?.copyWith(color: warnColor)),
                const SizedBox(height: 4),
                Text(
                  day.target != null
                      ? 'Cel: ${day.target!.range} · zjedzone ${day.eaten.kcal} kcal'
                      : 'Zjedzone ${day.eaten.kcal} kcal',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ],
            ),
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
}

class _MealRow extends StatelessWidget {
  const _MealRow({required this.meal});

  final DietMeal meal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.lunch_dining_outlined, size: 20),
      title: Text(meal.name),
      subtitle: meal.time.isEmpty ? null : Text(meal.time),
      trailing: Text('${meal.estimate.label} kcal', style: theme.textTheme.bodyMedium),
    );
  }
}

class _PlannedRow extends StatelessWidget {
  const _PlannedRow({required this.entry});

  final DietMenuEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.radio_button_unchecked, size: 20),
      title: Text(entry.name),
      subtitle: Text(slotLabel(entry.slot)),
      trailing: Text('${entry.estimate.label} kcal',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.outline)),
    );
  }
}
