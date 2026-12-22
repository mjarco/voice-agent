import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/recipe_filter.dart';

import 'package:desk_agent/features/diet/diet_providers.dart';

final _hhmm = RegExp(r'^\d{1,2}:\d{2}$');

/// "8:05" → "08:05"; the hour as PA reads it.
String _padTime(String t) => t.padLeft(5, '0');

/// The correction of a meal, the phone's sheet as a dialog (A13 D1): kcal
/// with its range, protein and the hour; it sends only what changed. Usuń
/// removes the meal. True when the meal was changed or removed.
Future<bool> showMealCorrection(BuildContext context, DietMeal meal) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _MealCorrectionDialog(meal: meal),
  );
  return changed ?? false;
}

class _MealCorrectionDialog extends ConsumerStatefulWidget {
  const _MealCorrectionDialog({required this.meal});

  final DietMeal meal;

  @override
  ConsumerState<_MealCorrectionDialog> createState() =>
      _MealCorrectionDialogState();
}

class _MealCorrectionDialogState extends ConsumerState<_MealCorrectionDialog> {
  late final _kcal =
      TextEditingController(text: '${widget.meal.estimate.kcal}');
  late final _low = TextEditingController(text: '${widget.meal.estimate.low}');
  late final _high =
      TextEditingController(text: '${widget.meal.estimate.high}');
  late final _protein = TextEditingController(
    text: widget.meal.estimate.proteinG == null
        ? ''
        : widget.meal.estimate.proteinG!.round().toString(),
  );
  late final _time = TextEditingController(text: widget.meal.time);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_kcal, _low, _high, _protein, _time]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.meal.estimate;
    final kcal = int.tryParse(_kcal.text.trim());
    final low = int.tryParse(_low.text.trim());
    final high = int.tryParse(_high.text.trim());
    final protein = double.tryParse(_protein.text.trim().replaceAll(',', '.'));
    final time = _time.text.trim();
    if (kcal == null || kcal <= 0) {
      setState(() => _error = 'Podaj kcal');
      return;
    }
    if (time.isNotEmpty && !_hhmm.hasMatch(time)) {
      setState(() => _error = 'Godzina jako GG:MM');
      return;
    }
    final rangeChanged = low != e.low || high != e.high;
    final proteinChanged =
        protein != e.proteinG?.roundToDouble();
    final estimateChanged = kcal != e.kcal || rangeChanged || proteinChanged;
    final timeChanged = time.isNotEmpty && _padTime(time) != widget.meal.time;
    if (!estimateChanged && !timeChanged) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(dietRepositoryProvider).editMeal(
            widget.meal.id,
            kcal: estimateChanged ? kcal : null,
            low: estimateChanged && rangeChanged ? low : null,
            high: estimateChanged && rangeChanged ? high : null,
            proteinG: estimateChanged && proteinChanged ? protein : null,
            time: timeChanged ? _padTime(time) : null,
          );
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (err) {
      if (mounted) {
        setState(() {
          _error = '$err';
          _busy = false;
        });
      }
    }
  }

  Future<void> _remove() async {
    setState(() => _busy = true);
    try {
      await ref.read(dietRepositoryProvider).removeMeal(widget.meal.id);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (err) {
      if (mounted) {
        setState(() {
          _error = '$err';
          _busy = false;
        });
      }
    }
  }

  Widget _number(TextEditingController c, String label, Key key) => Expanded(
        child: TextField(
          key: key,
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.meal.name),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              _number(_kcal, 'kcal', const Key('correction-kcal')),
              const SizedBox(width: 12),
              _number(_low, 'od', const Key('correction-low')),
              const SizedBox(width: 12),
              _number(_high, 'do', const Key('correction-high')),
            ]),
            Row(children: [
              _number(_protein, 'białko, g', const Key('correction-protein')),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('correction-time'),
                  controller: _time,
                  decoration: const InputDecoration(labelText: 'godzina'),
                ),
              ),
            ]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    key: const Key('correction-error'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('correction-remove'),
          onPressed: _busy ? null : _remove,
          child: const Text('Usuń'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('correction-save'),
          onPressed: _busy ? null : _save,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}

/// A meal outside the menu and the recipes, as the web's form (A13 D1): its
/// name, kcal and, optionally, the hour today. The meal logged, or null.
Future<DietMeal?> showLogMeal(BuildContext context) {
  return showDialog<DietMeal>(
    context: context,
    builder: (_) => const _LogMealDialog(),
  );
}

class _LogMealDialog extends ConsumerStatefulWidget {
  const _LogMealDialog();

  @override
  ConsumerState<_LogMealDialog> createState() => _LogMealDialogState();
}

class _LogMealDialogState extends ConsumerState<_LogMealDialog> {
  final _name = TextEditingController();
  final _kcal = TextEditingController();
  final _time = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _kcal, _time]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final kcal = int.tryParse(_kcal.text.trim());
    final time = _time.text.trim();
    if (name.isEmpty || kcal == null || kcal < 0) {
      setState(() => _error = 'Posiłek potrzebuje nazwy i kcal');
      return;
    }
    if (time.isNotEmpty && !_hhmm.hasMatch(time)) {
      setState(() => _error = 'Godzina jako GG:MM');
      return;
    }
    setState(() => _busy = true);
    try {
      final meal = await ref.read(dietRepositoryProvider).logMeal(
            name: name,
            kcal: kcal,
            time: time.isEmpty ? null : _padTime(time),
          );
      if (mounted) Navigator.of(context).pop(meal);
    } on Object catch (err) {
      if (mounted) {
        setState(() {
          _error = '$err';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Inny posiłek'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('log-meal-name'),
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'co'),
            ),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('log-meal-kcal'),
                  controller: _kcal,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'kcal'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('log-meal-time'),
                  controller: _time,
                  decoration: const InputDecoration(
                      labelText: 'godzina (puste: teraz)'),
                  onSubmitted: (_) => _save(),
                ),
              ),
            ]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    key: const Key('log-meal-error'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('log-meal-save'),
          onPressed: _busy ? null : _save,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}

/// Picks one own meal, with a search over the name, portion, ingredients and
/// tags (`pa_core`'s filter, the phone's and the web's). Null when closed.
/// [title] names what the pick is for.
Future<DietOwnMeal?> pickOwnMeal(BuildContext context,
    {String title = 'Z własnych'}) {
  return showDialog<DietOwnMeal>(
    context: context,
    builder: (_) => _OwnMealPicker(title: title),
  );
}

class _OwnMealPicker extends StatelessWidget {
  const _OwnMealPicker({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        height: 420,
        child: OwnMealList(onPick: (m) => Navigator.of(context).pop(m)),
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

/// The own meals with a search over the name, portion, ingredients and tags
/// (`pa_core`'s filter, the phone's and the web's); a click picks one.
class OwnMealList extends ConsumerStatefulWidget {
  const OwnMealList({super.key, required this.onPick});

  final ValueChanged<DietOwnMeal> onPick;

  @override
  ConsumerState<OwnMealList> createState() => _OwnMealListState();
}

class _OwnMealListState extends ConsumerState<OwnMealList> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return ref.watch(ownMealsProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (all) {
            if (all.isEmpty) {
              return const Center(
                child: Text(
                    'Nie masz jeszcze własnych posiłków. Dodaj przepis w Przepisach.'),
              );
            }
            final shown = filterOwnMeals(all, query: _query);
            return Column(
              children: [
                TextField(
                  key: const Key('own-meal-search'),
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Szukaj',
                  ),
                  onChanged: (q) => setState(() => _query = q),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      for (final m in shown)
                        ListTile(
                          key: Key('own-meal-${m.id}'),
                          dense: true,
                          title: Text(m.name),
                          subtitle: m.portion.isEmpty ? null : Text(m.portion),
                          trailing: Text('${m.estimate.label} kcal'),
                          onTap: () => widget.onPick(m),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
  }
}
