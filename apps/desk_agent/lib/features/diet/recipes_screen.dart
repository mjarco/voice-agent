import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/recipe_filter.dart';

import 'package:desk_agent/features/common/mention_text.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';
import 'package:desk_agent/features/diet/recipe_form_screen.dart';

/// Przepisy — the own meals as recipes (A13 D4, the web's recipes): a
/// search, tag chips with their counts and "bez przepisu", and Nowy; a click
/// opens the recipe. Pushed from Jedzenie.
class RecipesScreen extends ConsumerStatefulWidget {
  const RecipesScreen({super.key});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends ConsumerState<RecipesScreen> {
  String _query = '';
  final _tags = <String>{};

  /// The chat box keeps its talk while the list changes under it.
  final _chatKey = GlobalKey();
  bool _noMethod = false;

  Future<void> _new() async {
    final saved = await openRecipeForm(context);
    if (saved != null && mounted) await openRecipe(context, saved);
  }

  @override
  Widget build(BuildContext context) {
    final own = ref.watch(ownMealsProvider);
    // ⌘N a new recipe, ⌘R read again, ↑ ↓ Enter over the recipes (A29).
    return ShortcutScope(
      onNew: _new,
      newLabel: 'Nowy przepis',
      onRefresh: () => ref.invalidate(ownMealsProvider),
      child: Scaffold(
      appBar: AppBar(
        title: const Text('Przepisy'),
        actions: [
          IconButton(
            tooltip: 'Odśwież',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(ownMealsProvider),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const Key('recipes-new'),
              onPressed: _new,
              icon: const Icon(Icons.add),
              label: const Text('Nowy'),
            ),
          ),
        ],
      ),
      // A31: "chcę móc stworzyć nowy przepis z agentem" — a diet talk beside
      // the recipes, whose agent keeps recipes (keep_own_meal); the list is
      // read again after each answer.
      body: ChatBeside(
        chat: ChatPanelHost.panel(
          context,
          ChatPanelSpec(
            subject: UtteranceSubject.diet,
            title: 'Nowy przepis z agentem',
            hint: 'Opisz albo wklej przepis, np. „leczo: cukinia, papryka, '
                'kiełbasa, cebula; na 4 porcje”. Agent zapisze go w '
                'przepisach i oszacuje kcal porcji.',
            onAnswered: () {
              if (mounted) ref.invalidate(ownMealsProvider);
            },
            text: ref.read(panelTextProvider('recipes')),
          ),
          key: _chatKey,
        ),
        child: own.when(
        // Keeps what it shows while it reads again (a change notice, ⌘R).
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => SectionError(
          message: '$e',
          onRetry: () => ref.invalidate(ownMealsProvider),
        ),
        data: (all) {
          // A tag no recipe carries any more stops filtering, as on the web.
          final carried = {for (final m in all) ...m.tags};
          _tags.removeWhere((t) => !carried.contains(t));
          final shown = filterOwnMeals(all,
              query: _query, tags: _tags, noMethod: _noMethod);
          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            children: [
              TextField(
                key: const Key('recipes-search'),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Szukaj w nazwie, składnikach, tagach',
                ),
                onChanged: (q) => setState(() => _query = q),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final (tag, n)
                      in tagCounts(shown, chosen: _tags))
                    FilterChip(
                      key: Key('recipes-tag-$tag'),
                      label: Text('$tag $n'),
                      selected: _tags.contains(tag),
                      onSelected: (on) => setState(
                          () => on ? _tags.add(tag) : _tags.remove(tag)),
                    ),
                  FilterChip(
                    key: const Key('recipes-no-method'),
                    label: const Text('bez przepisu'),
                    selected: _noMethod,
                    onSelected: (on) => setState(() => _noMethod = on),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (all.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Center(child: Text('Nie masz jeszcze przepisów.')),
                ),
              if (all.isNotEmpty)
                Text(plural(shown.length, 'przepis', 'przepisy', 'przepisów'),
                    style: Theme.of(context).textTheme.labelMedium),
              for (final (i, m) in shown.indexed)
                KeyRow(
                  index: i,
                  id: 'recipe-${m.id}',
                  onOpen: () => openRecipe(context, m),
                  onEdit: () => openRecipeForm(context, edit: m),
                  child: ListTile(
                    key: Key('recipe-row-${m.id}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(m.name),
                    subtitle:
                        m.tags.isEmpty ? null : Text(m.tags.join(' · ')),
                    trailing: Text('${m.estimate.label} kcal'),
                    onTap: () => openRecipe(context, m),
                  ),
                ),
            ],
          );
        },
      ),
      ),
      ),
    );
  }
}

/// Opens one recipe's page.
Future<void> openRecipe(BuildContext context, DietOwnMeal meal) {
  return pushDeskPage<void>(
    context,
    RecipePageRequest(meal.id, initial: meal),
    (_) => RecipeScreen(id: meal.id, initial: meal),
  );
}

/// One recipe (A13 D4): kcal and portion, tags, Zjedzone teraz, Zaplanuj,
/// Edytuj and Usuń; its coming plans, each taken off with ×; the ingredients
/// and the method numbered. Read from the recipes, so an edit shows at once.
class RecipeScreen extends ConsumerWidget {
  const RecipeScreen({super.key, required this.id, this.initial});

  final String id;
  final DietOwnMeal? initial;

  Future<void> _remove(
      BuildContext context, WidgetRef ref, DietOwnMeal m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Usunąć „${m.name}”?'),
        content: const Text(
            'Posiłki zjedzone i zaplanowane zachowają nazwę i kcal.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Nie')),
          FilledButton(
              key: const Key('recipe-remove-confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Usuń')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final navigator = Navigator.of(context);
    final removed = await runDietWrite(context, ref, () async {
      await ref.read(dietRepositoryProvider).removeOwnMeal(m.id);
      return 'Usunięty: ${m.name}';
    });
    if (removed) navigator.pop();
  }

  Future<bool> _eat(BuildContext context, WidgetRef ref, DietOwnMeal m) {
    final repo = ref.read(dietRepositoryProvider);
    DietMeal? made;
    return runDietWrite(
      context,
      ref,
      () async {
        made = await repo.eatOwnMeal(m.id);
        return 'Zapisane: ${made!.name} · ${made!.estimate.label} kcal';
      },
      undoFor: (_) {
        final meal = made;
        return meal == null ? null : () => repo.removeMeal(meal.id);
      },
    );
  }

  Future<void> _plan(BuildContext context, WidgetRef ref, DietOwnMeal m) async {
    final now = ref.read(dietClockProvider)();
    final picked = await showDialog<(List<String>, String)>(
      context: context,
      builder: (_) => _PlanDaysDialog(meal: m, now: now),
    );
    if (picked == null || !context.mounted) return;
    final (days, slot) = picked;
    final repo = ref.read(dietRepositoryProvider);
    final made = <DietMenuEntry>[];
    await runDietWrite(
      context,
      ref,
      () async {
        final failed = <String>[];
        // One plan per day, one at a time, so a refusal names its day.
        for (final day in days) {
          try {
            made.add(await repo.planOwnMeal(
                day: day, slot: slot, ownMealId: m.id));
          } on Object catch (e) {
            failed.add('${_dayName(day, now)}: $e');
          }
        }
        return [
          if (made.isNotEmpty)
            'Zaplanowane: ${m.name} · ${slotLabel(slot)}, '
                '${made.map((e) => _dayName(e.day, now)).join(', ')}',
          if (failed.isNotEmpty) 'Nie zaplanowane: ${failed.join('; ')}',
        ].join(' · ');
      },
      undoFor: (_) => made.isEmpty
          ? null
          : () async {
              for (final e in made) {
                await repo.unplan(e.id);
              }
            },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final all = ref.watch(ownMealsProvider);
    final found = all.valueOrNull?.where((m) => m.id == id).firstOrNull;
    final meal = found ?? (all.hasValue ? null : initial);
    if (meal == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: all.isLoading
              ? const CircularProgressIndicator()
              : const Text('Tego przepisu już nie ma.'),
        ),
      );
    }
    final now = ref.watch(dietClockProvider)();
    final plans = [
      for (final e in ref.watch(dietMenuProvider).valueOrNull ?? const [])
        if (e.ownMealId == meal.id && !e.eaten) e,
    ]..sort((a, b) => a.day != b.day
        ? a.day.compareTo(b.day)
        : slotOrder(a.slot).compareTo(slotOrder(b.slot)));
    final muted =
        theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline);
    return ShortcutScope(
      onEdit: () => openRecipeForm(context, edit: meal),
      child: Scaffold(
      appBar: AppBar(
        title: Text(meal.name),
        actions: [
          TextButton.icon(
            key: const Key('recipe-edit'),
            onPressed: () => openRecipeForm(context, edit: meal),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edytuj'),
          ),
          TextButton.icon(
            key: const Key('recipe-remove'),
            onPressed: () => _remove(context, ref, meal),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Usuń'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      // A31: changes to this recipe through the agent; the first message
      // names it, so the agent knows which one.
      body: ChatBeside(
        chat: ChatPanelHost.panel(
          context,
          ChatPanelSpec(
            subject: UtteranceSubject.diet,
            title: 'Zmiany z agentem',
            hint: 'Napisz, co zmienić, np. „dopisz sposób przygotowania”, '
                '„zamień kiełbasę na ciecierzycę i przelicz kcal”.',
            leadIn: 'Przepis „${meal.name}”:',
            onAnswered: () => ref.invalidate(ownMealsProvider),
            text: ref.read(panelTextProvider('recipe:$id')),
          ),
          key: ValueKey('recipe-chat-$id'),
        ),
        child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        children: [
          Text(
            [
              '${meal.estimate.label} kcal',
              if (meal.estimate.proteinG != null)
                'białko ${meal.estimate.proteinG!.round()} g',
              if (meal.portion.isNotEmpty) meal.portion,
            ].join(' · '),
            style: theme.textTheme.titleMedium,
          ),
          if (meal.tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 6, children: [
                for (final t in meal.tags) Chip(label: Text(t)),
              ]),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                key: const Key('recipe-plan'),
                onPressed: () => _plan(context, ref, meal),
                icon: const Icon(Icons.event, size: 18),
                label: const Text('Zaplanuj'),
              ),
              OutlinedButton.icon(
                key: const Key('recipe-eat'),
                onPressed: () => _eat(context, ref, meal),
                icon: const Icon(Icons.restaurant, size: 18),
                label: const Text('Zjedzone teraz'),
              ),
            ],
          ),
          if (plans.isNotEmpty)
            Padding(
              key: const Key('recipe-plans'),
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('W jadłospisie:', style: theme.textTheme.bodyMedium),
                  for (final e in plans)
                    InputChip(
                      key: Key('recipe-plan-${e.id}'),
                      label: Text(
                          '${_dayName(e.day, now)}, ${slotLabel(e.slot)}'),
                      deleteButtonTooltipMessage: 'Zdejmij z jadłospisu',
                      onDeleted: () => runDietWrite(context, ref, () async {
                        await ref.read(dietRepositoryProvider).unplan(e.id);
                        return 'Zdjęte z jadłospisu';
                      }),
                    ),
                ],
              ),
            ),
          LinksPart(
            thing: MentionRef(MentionRef.recipe, id),
            wrap: (part) =>
                Padding(padding: const EdgeInsets.only(top: 20), child: part),
          ),
          const SizedBox(height: 20),
          Text('Składniki', style: theme.textTheme.titleSmall),
          for (final i in meal.ingredients)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: MentionText('• ${i.label}', source: MentionRef(MentionRef.recipe, id)),
            ),
          const SizedBox(height: 20),
          Text('Przygotowanie', style: theme.textTheme.titleSmall),
          if (meal.steps.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Bez przepisu — dopisz kroki w Edytuj.', style: muted),
            ),
          for (var i = 0; i < meal.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 24, child: Text('${i + 1}.')),
                  Expanded(
                    child: MentionText(source: MentionRef(MentionRef.recipe, id), meal.steps[i]
                        .split('\n')
                        .asMap()
                        .entries
                        .map((l) => l.key == 0 ? l.value : '– ${l.value}')
                        .join('\n')),
                  ),
                ],
              ),
            ),
        ],
      ),
      ),
      ),
    );
  }
}

/// "dziś", "jutro" or "śr 23.12".
String _dayName(String key, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final diff = parseDay(key).difference(today).inDays;
  if (diff == 0) return 'dziś';
  if (diff == 1) return 'jutro';
  return dayLabel(parseDay(key));
}

/// The web's Plan: chips of today and the six days after it, the next
/// mealtime's day chosen, and one mealtime for all. Returns (days, slot).
class _PlanDaysDialog extends StatefulWidget {
  const _PlanDaysDialog({required this.meal, required this.now});

  final DietOwnMeal meal;
  final DateTime now;

  @override
  State<_PlanDaysDialog> createState() => _PlanDaysDialogState();
}

class _PlanDaysDialogState extends State<_PlanDaysDialog> {
  late final DateTime _today =
      DateTime(widget.now.year, widget.now.month, widget.now.day);
  final _chosen = <String>{};
  late String _slot;

  @override
  void initState() {
    super.initState();
    final (day, slot) = nextMealtime(widget.now);
    _chosen.add(dayKey(day));
    _slot = slot;
  }

  @override
  Widget build(BuildContext context) {
    final n = _chosen.length;
    return AlertDialog(
      title: Text('Zaplanuj · ${widget.meal.name}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (var i = 0; i < dietMenuDays; i++)
                  Builder(builder: (_) {
                    final key = dayKey(_today.add(Duration(days: i)));
                    return FilterChip(
                      key: Key('recipe-plan-day-$key'),
                      label: Text(_dayName(key, widget.now)),
                      selected: _chosen.contains(key),
                      onSelected: (on) => setState(
                          () => on ? _chosen.add(key) : _chosen.remove(key)),
                    );
                  }),
              ],
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const Key('recipe-plan-slot'),
              initialValue: _slot,
              decoration: const InputDecoration(labelText: 'pora'),
              items: [
                for (final (slot, label) in dietSlots)
                  DropdownMenuItem(value: slot, child: Text(label)),
              ],
              onChanged: (v) => setState(() => _slot = v ?? _slot),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('recipe-plan-submit'),
          onPressed: n == 0
              ? null
              : () => Navigator.of(context)
                  .pop((_chosen.toList()..sort(), _slot)),
          child: Text(n > 1 ? 'Zaplanuj na $n dni' : 'Zaplanuj'),
        ),
      ],
    );
  }
}
