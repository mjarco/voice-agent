import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/features/common/needs.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';
import 'package:desk_agent/features/diet/meal_dialogs.dart';

/// Jadłospis — the menu from today for a week, by mealtime (A13 D3, the
/// phone's menu): Dodaj on a day places an own meal at a mealtime, a click on
/// an entry not eaten yet takes it off, asked first. Pushed from Jedzenie.
/// A table of days and mealtimes with a sum per day (Z13); in a narrow window
/// the days one under the other.
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  // ⌘R reads the menu again (A29).
  @override
  Widget build(BuildContext context, WidgetRef ref) => ShortcutScope(
    onRefresh: () => ref.invalidate(dietMenuProvider),
    child: _page(context, ref),
  );

  Widget _page(BuildContext context, WidgetRef ref) {
    // By the page's own context: the part that asked is gone when the window
    // was narrowed under the question, and the answer still counts.
    void add(DateTime day, DateTime today, {String slot = 'lunch'}) =>
        _add(context, ref, day, today, slot: slot);
    void remove(DietMenuEntry e) => _remove(context, ref, e);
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
        data: (entries) => LayoutBuilder(
          builder: (_, box) => box.maxWidth < SignalColumns.twoFrom
              ? ListView(
                  key: const Key('menu-list'),
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  children: [
                    for (var i = 0; i < dietMenuDays; i++)
                      _Day(
                        day: DateTime(today.year, today.month, today.day + i),
                        today: today,
                        entries: entries,
                        onAdd: add,
                        onRemove: remove,
                      ),
                  ],
                )
              : _Table(
                  today: today,
                  entries: entries,
                  onAdd: add,
                  onRemove: remove,
                ),
        ),
      ),
    );
  }
}

typedef _AddMeal = void Function(DateTime day, DateTime today, {String slot});

/// Asks for an own meal and puts it on [day], at [slot] unless another
/// mealtime is picked.
Future<void> _add(
  BuildContext context,
  WidgetRef ref,
  DateTime day,
  DateTime today, {
  String slot = 'lunch',
}) async {
  final key = dayKey(day);
  final picked = await showDialog<(String, DietOwnMeal)>(
    context: context,
    builder: (_) => PlanDialog(
      title: dayLabel(day, today: today),
      slot: slot,
    ),
  );
  if (picked == null || !context.mounted) return;
  final (at, meal) = picked;
  await runDietWrite(context, ref, () async {
    await ref
        .read(dietRepositoryProvider)
        .planOwnMeal(day: key, slot: at, ownMealId: meal.id);
    return 'W jadłospisie: ${meal.name} · ${slotLabel(at)}';
  });
}

/// What [e] needs, and taking it off the menu, asked first.
Future<void> _remove(
  BuildContext context,
  WidgetRef ref,
  DietMenuEntry e,
) async {
  final off = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(e.name),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Its ingredients, to answer one by one (N2).
              NeedsPart(
                kind: NeedSubjectKind.meal,
                id: e.id,
                wrap: (part) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: part,
                ),
              ),
              const Text('Zdjąć z jadłospisu?'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Nie'),
        ),
        FilledButton(
          key: const Key('menu-remove-confirm'),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Zdejmij'),
        ),
      ],
    ),
  );
  if (off != true || !context.mounted) return;
  await runDietWrite(context, ref, () async {
    await ref.read(dietRepositoryProvider).unplan(e.id);
    return 'Zdjęte: ${e.name}';
  });
}

/// The week as a table: the days across, the mealtimes down.
class _Table extends ConsumerWidget {
  const _Table({
    required this.today,
    required this.entries,
    required this.onAdd,
    required this.onRemove,
  });

  final _AddMeal onAdd;
  final void Function(DietMenuEntry) onRemove;

  final DateTime today;
  final List<DietMenuEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final targets = ref.watch(dietTargetsProvider).valueOrNull ?? const [];
    final days = [
      for (var i = 0; i < dietMenuDays; i++)
        DateTime(today.year, today.month, today.day + i),
    ];
    final keys = [for (final d in days) dayKey(d)];
    // The mealtimes PA knows, and any other it gives.
    final slots = <String>[
      for (final (slot, _) in dietSlots) slot,
      ...{
        for (final e in entries)
          if (keys.contains(e.day) && !dietSlots.any((s) => s.$1 == e.slot))
            e.slot,
      },
    ];
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    Widget sum(String key) {
      final mine = [
        for (final e in entries)
          if (e.day == key) e,
      ];
      if (mine.isEmpty) return Text('—', style: quiet);
      final kcal = mine.fold(0, (n, e) => n + e.estimate.kcal);
      final target = targetOn(targets, key);
      final tone = target == null
          ? SignalTone.none
          : kcal > target.kcalMax
          ? SignalTone.overdue
          : kcal < target.kcalMin
          ? SignalTone.waiting
          : SignalTone.moved;
      return Text(
        '$kcal kcal',
        key: Key('menu-sum-$key'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: toneColors(context, tone)?.ink,
        ),
      );
    }

    return SingleChildScrollView(
      key: const Key('menu-table'),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Table(
        columnWidths: const {0: FixedColumnWidth(96)},
        // The cells of a mealtime are as high as its fullest one.
        defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
        children: [
          TableRow(
            children: [
              const SizedBox.shrink(),
              for (final d in days)
                Row(
                  children: [
                    // As far in as the cells under it, the plus right after.
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        dayLabel(d),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: d == today ? scheme.primary : null,
                        ),
                      ),
                    ),
                    // Another meal at any mealtime, also one that has some.
                    IconButton(
                      key: Key('menu-add-${dayKey(d)}'),
                      tooltip: 'Dodaj posiłek',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      onPressed: () => onAdd(d, today),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
            ],
          ),
          for (final slot in slots)
            TableRow(
              children: [
                TableCell(
                  verticalAlignment: TableCellVerticalAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(slotLabel(slot), style: quiet),
                  ),
                ),
                for (final (i, d) in days.indexed)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: _Cell(
                      key: Key('menu-cell-${keys[i]}-$slot'),
                      entries: [
                        for (final e in entries)
                          if (e.day == keys[i] && e.slot == slot) e,
                      ],
                      onAdd: () => onAdd(d, today, slot: slot),
                      onRemove: onRemove,
                    ),
                  ),
              ],
            ),
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('razem', style: quiet),
              ),
              for (final key in keys)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                  child: sum(key),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One mealtime of one day: its meals, or a plus.
class _Cell extends StatelessWidget {
  const _Cell({
    super.key,
    required this.entries,
    required this.onAdd,
    required this.onRemove,
  });

  final void Function(DietMenuEntry) onRemove;

  final List<DietMenuEntry> entries;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = kindColor(context, 'ongoing');
    const height = BoxConstraints(minHeight: 72);
    if (entries.isEmpty) {
      return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Tooltip(
          message: 'Dodaj posiłek',
          child: InkWell(
            onTap: onAdd,
            child: ConstrainedBox(
              constraints: height,
              child: Center(
                child: Icon(
                  Icons.add,
                  size: 18,
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: const BorderRadius.horizontal(
        left: Radius.circular(4),
        right: Radius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Container(
        constraints: height,
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: color, width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in entries)
              InkWell(
                key: Key('menu-entry-${e.id}'),
                onTap: e.eaten ? null : () => onRemove(e),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 6, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.name, style: theme.textTheme.bodyMedium),
                      Text(
                        e.eaten ? '✓ zjedzone' : '${e.estimate.kcal} kcal',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: e.eaten
                              ? toneColors(context, SignalTone.moved)!.ink
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.day,
    required this.today,
    required this.entries,
    required this.onAdd,
    required this.onRemove,
  });

  final _AddMeal onAdd;
  final void Function(DietMenuEntry) onRemove;

  final DateTime day;
  final DateTime today;
  final List<DietMenuEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = dayKey(day);
    final mine = [
      for (final e in entries)
        if (e.day == key) e,
    ]..sort((a, b) => slotOrder(a.slot).compareTo(slotOrder(b.slot)));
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
                  child: Text(
                    dayLabel(day, today: today),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  key: Key('menu-add-$key'),
                  onPressed: () => onAdd(day, today),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Dodaj'),
                ),
              ],
            ),
            if (mine.isEmpty)
              Text(
                'nic nie zaplanowane',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            for (final e in mine)
              ListTile(
                key: Key('menu-entry-${e.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 130, child: Text(slotLabel(e.slot))),
                title: Text(e.name),
                trailing: Text(
                  e.eaten ? '✓ zjedzone' : '${e.estimate.kcal} kcal',
                ),
                onTap: e.eaten ? null : () => onRemove(e),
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
