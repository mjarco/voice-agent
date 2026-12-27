import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';
import 'package:desk_agent/features/diet/meal_dialogs.dart';

/// Jadłospis — the menu from today for a week, by mealtime (A13 D3, the
/// phone's menu): Dodaj on a day places an own meal at a mealtime, a click on
/// an entry not eaten yet takes it off, asked first. Pushed from Jedzenie.
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  // ⌘R reads the menu again (A29).
  @override
  Widget build(BuildContext context, WidgetRef ref) => ShortcutScope(
    onRefresh: () => ref.invalidate(dietMenuProvider),
    child: _page(context, ref),
  );

  Widget _page(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(dietMenuProvider);
    final n = ref.watch(dietClockProvider)();
    final today = DateTime(n.year, n.month, n.day);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Jadłospis'),
        actions: [
          IconButton(
            tooltip: 'Odśwież',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(dietMenuProvider),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: menu.when(
        // Keeps what it shows while it reads again (a change notice, ⌘R).
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => SectionError(
          message: '$e',
          onRetry: () => ref.invalidate(dietMenuProvider),
        ),
        data: (entries) => ListView(
          key: const Key('menu-list'),
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            for (var i = 0; i < dietMenuDays; i++)
              _Day(
                day: today.add(Duration(days: i)),
                today: today,
                entries: entries,
              ),
          ],
        ),
      ),
    );
  }
}

class _Day extends ConsumerWidget {
  const _Day({required this.day, required this.today, required this.entries});

  final DateTime day;
  final DateTime today;
  final List<DietMenuEntry> entries;

  Future<void> _add(BuildContext context, WidgetRef ref, String key) async {
    final picked = await showDialog<(String, DietOwnMeal)>(
      context: context,
      builder: (_) => PlanDialog(title: dayLabel(day, today: today)),
    );
    if (picked == null || !context.mounted) return;
    final (slot, meal) = picked;
    await runDietWrite(context, ref, () async {
      await ref
          .read(dietRepositoryProvider)
          .planOwnMeal(day: key, slot: slot, ownMealId: meal.id);
      return 'W jadłospisie: ${meal.name} · ${slotLabel(slot)}';
    });
  }

  Future<void> _remove(
      BuildContext context, WidgetRef ref, DietMenuEntry e) async {
    final off = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(e.name),
        content: const Text('Zdjąć z jadłospisu?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Nie')),
          FilledButton(
              key: const Key('menu-remove-confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Zdejmij')),
        ],
      ),
    );
    if (off != true || !context.mounted) return;
    await runDietWrite(context, ref, () async {
      await ref.read(dietRepositoryProvider).unplan(e.id);
      return 'Zdjęte: ${e.name}';
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final key = dayKey(day);
    final mine = [for (final e in entries) if (e.day == key) e]
      ..sort((a, b) => slotOrder(a.slot).compareTo(slotOrder(b.slot)));
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(dayLabel(day, today: today),
                      style: theme.textTheme.titleMedium),
                ),
                TextButton.icon(
                  key: Key('menu-add-$key'),
                  onPressed: () => _add(context, ref, key),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Dodaj'),
                ),
              ],
            ),
            if (mine.isEmpty)
              Text('nic nie zaplanowane',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline)),
            for (final e in mine)
              ListTile(
                key: Key('menu-entry-${e.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 130, child: Text(slotLabel(e.slot))),
                title: Text(e.name),
                trailing: Text(e.eaten ? '✓ zjedzone' : '${e.estimate.kcal} kcal'),
                onTap: e.eaten ? null : () => _remove(context, ref, e),
              ),
          ],
        ),
      ),
    );
  }
}

/// A mealtime and an own meal to place on a day: the phone's Dodaj dialog,
/// with the search of the picker. Returns (slot, own meal), or null.
class PlanDialog extends ConsumerStatefulWidget {
  const PlanDialog({super.key, required this.title, this.slot = 'lunch'});

  final String title;
  final String slot;

  @override
  ConsumerState<PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends ConsumerState<PlanDialog> {
  late String _slot = widget.slot;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Dodaj · ${widget.title}'),
      content: SizedBox(
        width: 420,
        height: 460,
        child: Column(
          children: [
            DropdownButtonFormField<String>(
              key: const Key('menu-add-slot'),
              initialValue: _slot,
              decoration: const InputDecoration(labelText: 'pora'),
              items: [
                for (final (slot, label) in dietSlots)
                  DropdownMenuItem(value: slot, child: Text(label)),
              ],
              onChanged: (v) => setState(() => _slot = v ?? _slot),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: OwnMealList(
                onPick: (m) => Navigator.of(context).pop((_slot, m)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
      ],
    );
  }
}
