import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/features/diet/domain/diet_models.dart';
import 'package:voice_agent/features/diet/domain/recipe_filter.dart';
import 'package:voice_agent/features/diet/presentation/diet_providers.dart';
import 'package:voice_agent/features/diet/presentation/recipe_search_field.dart';

/// Own meals as recipes (assignment 2026-12-08-va-recipes, VA-1): a search,
/// tag chips with counts and "bez przepisu", rows of name, kcal and tags; a
/// tap opens the recipe. Adding and editing go through the conversation and
/// the web UI.
class OwnMealsScreen extends ConsumerStatefulWidget {
  const OwnMealsScreen({super.key});

  @override
  ConsumerState<OwnMealsScreen> createState() => _OwnMealsScreenState();
}

class _OwnMealsScreenState extends ConsumerState<OwnMealsScreen> {
  List<DietOwnMeal>? _meals;
  String? _error;
  final _search = TextEditingController();
  String _query = '';
  final _tags = <String>{};
  bool _noMethod = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await ref.read(dietRepositoryProvider).ownMeals();
      if (!mounted) return;
      setState(() {
        _meals = all;
        _error = null;
        // A tag no recipe carries any more stops filtering, as on the web.
        final carried = {for (final m in all) ...m.tags};
        _tags.removeWhere((t) => !carried.contains(t));
      });
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(DietOwnMeal m) async {
    await context.push('/diet/own-meals/${m.id}', extra: m);
    if (mounted) await _load();
  }

  void _clear() => setState(() {
        _search.clear();
        _query = '';
        _tags.clear();
        _noMethod = false;
      });

  @override
  Widget build(BuildContext context) {
    final meals = _meals;
    return Scaffold(
      appBar: AppBar(title: const Text('Przepisy')),
      body: meals == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : meals.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Brak. Powiedz agentowi, np. „zapamiętaj owsiankę: …”.', textAlign: TextAlign.center),
                  ),
                )
              : RefreshIndicator(onRefresh: _load, child: _list(meals)),
    );
  }

  Widget _list(List<DietOwnMeal> meals) {
    final theme = Theme.of(context);
    final shown = filterOwnMeals(meals, query: _query, tags: _tags, noMethod: _noMethod);
    final noMethodCount = filterOwnMeals(meals, query: _query, tags: _tags).where((m) => m.steps.isEmpty).length;
    final filtered = _query.isNotEmpty || _tags.isNotEmpty || _noMethod;
    return ListView(
      key: const Key('own-meals-list'),
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: RecipeSearchField(controller: _search, onChanged: (q) => setState(() => _query = q)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 6,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (tag, n) in tagCounts(shown, chosen: _tags))
                FilterChip(
                  key: Key('recipe-tag-$tag'),
                  label: Text('$tag $n'),
                  selected: _tags.contains(tag),
                  onSelected: (on) => setState(() => on ? _tags.add(tag) : _tags.remove(tag)),
                ),
              if (noMethodCount > 0 || _noMethod)
                FilterChip(
                  key: const Key('recipe-no-method'),
                  label: Text('bez przepisu $noMethodCount'),
                  selected: _noMethod,
                  onSelected: (on) => setState(() => _noMethod = on),
                ),
              if (filtered)
                TextButton(key: const Key('recipe-clear'), onPressed: _clear, child: const Text('Wyczyść')),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Text(
            shown.length == meals.length
                ? plural(meals.length, 'przepis', 'przepisy', 'przepisów')
                : '${shown.length} z ${plural(meals.length, 'przepisu', 'przepisów', 'przepisów')}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        if (shown.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Nic nie pasuje.', textAlign: TextAlign.center),
          )
        else
          // The recipes on one glass card (off-roadmap S3).
          GlassList(children: [
            for (final m in shown)
              GlassRow(
                key: Key('own-meal-${m.id}'),
                title: m.name,
                subtitle: [
                  '${m.estimate.label} kcal',
                  if (m.portion.isNotEmpty) m.portion,
                  m.steps.isEmpty ? 'bez przepisu' : plural(m.steps.length, 'krok', 'kroki', 'kroków'),
                  if (m.tags.isNotEmpty) m.tags.join(', '),
                ].join(' · '),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(m),
              ),
          ]),
      ],
    );
  }
}
