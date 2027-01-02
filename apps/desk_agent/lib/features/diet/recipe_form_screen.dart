import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/recipe_filter.dart';

import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/core/text_limit.dart';
import 'package:desk_agent/features/common/mentionable.dart';
import 'package:pa_core/core/models/field_limits.dart';
import 'package:flutter/services.dart';

/// The method in the form's text: one step per line; the lines inside a step
/// (bullets kept from a pin) as "- " lines under it, so an edit keeps them.
/// The web's `recipeStepsToText`.
String recipeStepsToText(List<String> steps) => steps
    .map((s) => s
        .split('\n')
        .asMap()
        .entries
        .map((l) => l.key == 0 ? l.value : '- ${l.value}')
        .join('\n'))
    .join('\n');

/// The form's text back into steps: a line starting with "- " belongs to the
/// step above it. The web's `recipeTextToSteps`.
List<String> recipeTextToSteps(String text) {
  final steps = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('- ') && steps.isNotEmpty) {
      steps[steps.length - 1] += '\n${line.substring(2).trim()}';
    } else {
      steps.add(line);
    }
  }
  return steps;
}

/// Opens the recipe form ([edit] null: a new recipe). The recipe saved, or
/// null; the recipes and the menu are read again after a save.
Future<DietOwnMeal?> openRecipeForm(BuildContext context,
    {DietOwnMeal? edit}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final saved = await Navigator.of(context).push<DietOwnMeal>(
    MaterialPageRoute(builder: (_) => RecipeFormScreen(edit: edit)),
  );
  if (saved != null) dietChangedBy(container.invalidate);
  return saved;
}

/// A recipe in a form, as the web's (A13 D4, the owner's M2 answer 2a): name
/// and portion; kcal per portion with its optional range and protein; tags,
/// comma-separated; ingredients with amounts, a row each; the method, a step
/// per line. `POST /diet/own-meals` for a new one, `PUT` for an edit.
class RecipeFormScreen extends ConsumerStatefulWidget {
  const RecipeFormScreen({super.key, this.edit});

  final DietOwnMeal? edit;

  @override
  ConsumerState<RecipeFormScreen> createState() => _RecipeFormScreenState();
}

class _IngredientRow {
  _IngredientRow([DietIngredient? i])
      : item = TextEditingController(text: i?.item ?? ''),
        amount = TextEditingController(text: i?.amount ?? '');

  final TextEditingController item;
  final TextEditingController amount;

  void dispose() {
    item.dispose();
    amount.dispose();
  }
}

class _RecipeFormScreenState extends ConsumerState<RecipeFormScreen> {
  late final DietOwnMeal? _m = widget.edit;
  late final _name = TextEditingController(text: _m?.name ?? '');
  late final _portion = TextEditingController(text: _m?.portion ?? '');
  late final _kcal =
      TextEditingController(text: _m == null ? '' : '${_m.estimate.kcal}');
  late final _low = TextEditingController(
      text: _m == null || _m.estimate.low == _m.estimate.kcal
          ? ''
          : '${_m.estimate.low}');
  late final _high = TextEditingController(
      text: _m == null || _m.estimate.high == _m.estimate.kcal
          ? ''
          : '${_m.estimate.high}');
  late final _protein = TextEditingController(
      text: _m?.estimate.proteinG == null
          ? ''
          : _formatProtein(_m!.estimate.proteinG!));
  late final _tags = TextEditingController(text: _m?.tags.join(', ') ?? '');
  late final _steps =
      TextEditingController(text: recipeStepsToText(_m?.steps ?? const []));
  late final List<_IngredientRow> _ings = [
    for (final i in _m?.ingredients ?? const <DietIngredient>[])
      _IngredientRow(i),
    _IngredientRow(),
  ];
  String? _error;
  bool _busy = false;

  static String _formatProtein(double g) =>
      g == g.roundToDouble() ? '${g.round()}' : '$g';

  @override
  void dispose() {
    for (final c in [_name, _portion, _kcal, _low, _high, _protein, _tags, _steps]) {
      c.dispose();
    }
    for (final r in _ings) {
      r.dispose();
    }
    super.dispose();
  }

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  Future<void> _save() async {
    final name = _name.text.trim();
    final kcal = _int(_kcal);
    final low = _int(_low);
    final high = _int(_high);
    final proteinText = _protein.text.trim().replaceAll(',', '.');
    final protein = double.tryParse(proteinText);
    final ingredients = [
      for (final r in _ings)
        if (r.item.text.trim().isNotEmpty)
          DietIngredient(item: r.item.text.trim(), amount: r.amount.text.trim()),
    ];
    String? problem;
    if (name.isEmpty) {
      problem = 'Przepis potrzebuje nazwy.';
    } else if (kcal == null || kcal < 0) {
      problem = 'Przepis potrzebuje kcal na porcję.';
    } else if (ingredients.isEmpty) {
      problem = 'Przepis potrzebuje co najmniej jednego składnika.';
    } else if ((low != null && low > kcal) || (high != null && high < kcal)) {
      problem = 'Zakres kcal musi obejmować kcal na porcję.';
    } else if (proteinText.isNotEmpty && protein == null) {
      problem = 'Białko jako liczba gramów.';
    }
    if (problem == null) {
      // POST keeps by name: a new recipe under a name already kept would
      // rewrite that one. Refuse, as the web does; edit that one instead.
      final all = ref.read(ownMealsProvider).valueOrNull ??
          await ref.read(dietRepositoryProvider).ownMeals();
      final taken = all
          .where((o) =>
              o.id != _m?.id && foldPl(o.name).trim() == foldPl(name).trim())
          .firstOrNull;
      if (taken != null) {
        problem =
            'Przepis „${taken.name}” już jest; otwórz go, żeby go zmienić.';
      }
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final draft = DietOwnMealDraft(
      name: name,
      portion: _portion.text.trim(),
      kcal: kcal!,
      low: low,
      high: high,
      proteinG: protein,
      ingredients: ingredients,
      steps: recipeTextToSteps(_steps.text),
      tags: [
        for (final t in _tags.text.split(','))
          if (t.trim().isNotEmpty) t.trim(),
      ],
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(dietRepositoryProvider);
      final saved = _m == null
          ? await repo.keepOwnMeal(draft)
          : await repo.editOwnMeal(_m.id, draft);
      if (mounted) Navigator.of(context).pop(saved);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _busy = false;
        });
      }
    }
  }

  Widget _field(TextEditingController c, String label, Key key,
          {bool number = false, String? hint, int? max}) =>
      TextField(
        key: key,
        controller: c,
        maxLength: max,
        maxLengthEnforcement: MaxLengthEnforcement.none,
        inputFormatters: [if (max != null) RuneLimit(max)],
        buildCounter: nearLimitCounter,
        keyboardType: number ? TextInputType.number : null,
        decoration: InputDecoration(labelText: label, hintText: hint),
      );

  // ⌘↩ saves, as "Zapisz" does (A29).
  @override
  Widget build(BuildContext context) =>
      SubmitScope(onSubmit: _busy ? null : _save, child: _page(context));

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_m == null ? 'Nowy przepis' : 'Edytuj · ${_m.name}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              key: const Key('recipe-save'),
              onPressed: _busy ? null : _save,
              child: const Text('Zapisz'),
            ),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_error!,
                      key: const Key('recipe-problem'),
                      style: TextStyle(color: theme.colorScheme.error)),
                ),
              Row(children: [
                Expanded(
                    flex: 2,
                    child: _field(_name, 'Nazwa', const Key('recipe-name'),
                        max: PaLimits.dietName)),
                const SizedBox(width: 16),
                Expanded(
                    child: _field(_portion, 'Porcja', const Key('recipe-portion'),
                        hint: 'np. miska')),
              ]),
              Row(children: [
                Expanded(
                    child: _field(_kcal, 'kcal na porcję',
                        const Key('recipe-kcal'),
                        number: true)),
                const SizedBox(width: 16),
                Expanded(
                    child: _field(_low, 'kcal od', const Key('recipe-low'),
                        number: true, hint: 'opcjonalnie')),
                const SizedBox(width: 16),
                Expanded(
                    child: _field(_high, 'kcal do', const Key('recipe-high'),
                        number: true, hint: 'opcjonalnie')),
                const SizedBox(width: 16),
                Expanded(
                    child: _field(_protein, 'białko, g',
                        const Key('recipe-protein'),
                        hint: 'opcjonalnie')),
              ]),
              _field(_tags, 'Tagi', const Key('recipe-tags'),
                  hint: 'po przecinku, np. śniadanie, szybkie, wege'),
              const SizedBox(height: 20),
              Text('Składniki', style: theme.textTheme.titleSmall),
              for (var i = 0; i < _ings.length; i++)
                Row(
                  key: Key('recipe-ing-$i'),
                  children: [
                    Expanded(
                      flex: 2,
                      child: Mentionable(
                        controller: _ings[i].item,
                        child: TextField(
                        key: Key('recipe-ing-item-$i'),
                        maxLength: PaLimits.dietIngredient,
                        maxLengthEnforcement: MaxLengthEnforcement.none,
                        inputFormatters: [RuneLimit(PaLimits.dietIngredient)],
                        buildCounter: nearLimitCounter,
                        controller: _ings[i].item,
                        decoration: const InputDecoration(hintText: 'składnik'),
                      ),),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: Key('recipe-ing-amount-$i'),
                        controller: _ings[i].amount,
                        decoration: const InputDecoration(hintText: 'ilość'),
                      ),
                    ),
                    IconButton(
                      key: Key('recipe-ing-remove-$i'),
                      tooltip: 'Usuń składnik',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _ings.length == 1
                          ? null
                          : () => setState(() => _ings.removeAt(i).dispose()),
                    ),
                  ],
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('recipe-ing-add'),
                  onPressed: () => setState(() => _ings.add(_IngredientRow())),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Składnik'),
                ),
              ),
              const SizedBox(height: 20),
              Mentionable(
                controller: _steps,
                child: TextField(
                key: const Key('recipe-steps'),
                controller: _steps,
                minLines: 5,
                maxLines: null,
                decoration: const InputDecoration(
                  labelText: 'Przygotowanie',
                  helperText:
                      'Krok w linii; linia od „- ” należy do kroku nad nią. Numery dochodzą przy pokazaniu.',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),),
            ],
          ),
        ),
      ),
    );
  }
}
