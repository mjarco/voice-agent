import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:voice_agent/features/diet/presentation/diet_providers.dart';
import 'package:voice_agent/features/diet/presentation/recipe_plan_panel.dart';
import 'package:voice_agent/core/widgets/mention_text.dart';
import 'package:pa_core/core/models/mention.dart';

/// One recipe (assignment 2026-12-08-va-recipes, VA-1 and VA-2): kcal and
/// portion, the tags, Zaplanuj and Zjedzone teraz, the ingredients with their
/// amounts, the method numbered; Usuń at the end. [initial] is the row the
/// list opened it from, shown at once; the page then reads the recipe again.
class RecipeScreen extends ConsumerStatefulWidget {
  const RecipeScreen({super.key, required this.id, this.initial});

  final String id;
  final DietOwnMeal? initial;

  @override
  ConsumerState<RecipeScreen> createState() => _RecipeScreenState();
}

class _RecipeScreenState extends ConsumerState<RecipeScreen> {
  late DietOwnMeal? _meal = widget.initial;
  bool _gone = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final all = await ref.read(dietRepositoryProvider).ownMeals();
      if (!mounted) return;
      final found = [for (final m in all) if (m.id == widget.id) m];
      setState(() {
        _meal = found.isEmpty ? null : found.first;
        _gone = found.isEmpty;
        _error = null;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _changed() => ref.read(dietChangedProvider.notifier).state++;

  Future<void> _eat(DietOwnMeal m) async {
    final repo = ref.read(dietRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final meal = await repo.eatOwnMeal(m.id);
      _changed();
      // Its Cofnij is for this meal, not one waiting in the queue (D8).
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: Text('Zapisane: ${meal.name} · ${meal.estimate.label} kcal'),
          duration: const Duration(seconds: 10),
          action: SnackBarAction(
            label: 'Cofnij',
            onPressed: () async {
              try {
                await repo.removeMeal(meal.id);
              } on Object catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('$e')));
              }
              // The snackbar outlives the page: the day reads itself again.
              if (mounted) _changed();
            },
          ),
        ));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _remove(DietOwnMeal m) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(m.name),
        content: const Text('Usunąć z przepisów? Zaplanowane dni zostają w jadłospisie.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Nie')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Usuń')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(dietRepositoryProvider).removeOwnMeal(m.id);
      messenger.showSnackBar(SnackBar(content: Text('Usunięte: ${m.name}')));
      if (mounted) context.pop();
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = _meal;
    return Scaffold(
      appBar: AppBar(title: Text(m?.name ?? 'Przepis')),
      body: m == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: _gone
                    ? const Text('Nie ma już tego przepisu.')
                    : _error == null
                        ? const CircularProgressIndicator()
                        : Text(_error!),
              ),
            )
          : RefreshIndicator(onRefresh: _load, child: _page(m)),
    );
  }

  Widget _page(DietOwnMeal m) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final protein = m.estimate.proteinG;
    return ListView(
      key: const Key('recipe-page'),
      padding: const EdgeInsets.only(top: 4, bottom: 32),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            [
              '${m.estimate.label} kcal',
              if (protein != null) '${protein.round()} g białka',
              if (m.portion.isNotEmpty) 'porcja: ${m.portion}',
            ].join(' · '),
            key: const Key('recipe-facts'),
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ),
        if (m.tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              // A pill fills the width a Wrap gives it; IntrinsicWidth keeps
              // it to its text (seen on the Pixel, D8).
              children: [for (final t in m.tags) IntrinsicWidth(child: GlassPill(t, minWidth: 0))],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: RecipePlanPanel(meal: m, onEat: () => _eat(m)),
        ),
        const SectionLabel('Składniki'),
        if (m.ingredients.isEmpty)
          const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Text('brak'))
        else
          GlassList(children: [
            for (final i in m.ingredients)
              GlassRow(title: i.item, trailing: i.amount.isEmpty ? null : Text(i.amount)),
          ]),
        const SectionLabel('Przygotowanie'),
        if (m.steps.isEmpty)
          Padding(
            key: const Key('recipe-no-method'),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Brak przepisu. Napisz w rozmowie: „dopisz przepis do ${m.name}”.',
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          )
        else
          GlassCard(
            key: const Key('recipe-steps'),
            padding: const EdgeInsets.fromLTRB(16, 14, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < m.steps.length; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GlassPill('${i + 1}', minWidth: 28),
                        const SizedBox(width: 12),
                        // A step keeps its own lines ("\n"), as the web shows them.
                        Expanded(
                          child: MentionText(
                            m.steps[i],
                            source: MentionRef(MentionRef.recipe, m.id),
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        LinksPart(thing: MentionRef(MentionRef.recipe, m.id)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('recipe-remove'),
              onPressed: () => _remove(m),
              icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
              label: Text('Usuń przepis', style: TextStyle(color: theme.colorScheme.error)),
            ),
          ),
        ),
      ],
    );
  }
}
