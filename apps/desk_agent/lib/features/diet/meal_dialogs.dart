import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/recipe_filter.dart';

import 'package:desk_agent/core/shortcuts/picker_search.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/core/text_limit.dart';
import 'package:pa_core/core/models/field_limits.dart';
import 'package:flutter/services.dart';

final _hhmm = RegExp(r'^\d{1,2}:\d{2}$');

/// "8:05" → "08:05"; the hour as PA reads it.
String _padTime(String t) => t.padLeft(5, '0');

/// A meal outside the menu and the recipes, as the web's form (A13 D1): its
/// name, kcal and, optionally, the hour today. The meal logged, or null.
/// [name] fills the name, as "Inny: ‹tekst›" of "Dodaj posiłek" does (A30);
/// the cursor then waits in kcal.
Future<DietMeal?> showLogMeal(BuildContext context, {String name = ''}) {
  return showDialog<DietMeal>(
    context: context,
    builder: (_) => _LogMealDialog(name: name),
  );
}

class _LogMealDialog extends ConsumerStatefulWidget {
  const _LogMealDialog({this.name = ''});

  final String name;

  @override
  ConsumerState<_LogMealDialog> createState() => _LogMealDialogState();
}

class _LogMealDialogState extends ConsumerState<_LogMealDialog> {
  late final _name = TextEditingController(text: widget.name);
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
              maxLength: PaLimits.dietName,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: [RuneLimit(PaLimits.dietName)],
              buildCounter: nearLimitCounter,
              autofocus: widget.name.isEmpty,
              decoration: const InputDecoration(labelText: 'co'),
            ),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const Key('log-meal-kcal'),
                  controller: _kcal,
                  autofocus: widget.name.isNotEmpty,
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

/// What "Dodaj posiłek" picked (A30): one of the own meals, or a meal by
/// name to be logged with its kcal.
typedef MealToAdd = ({DietOwnMeal? own, String? other});

/// "Dodaj posiłek" (⌘N in Jedzenie, A30): the search over the own meals,
/// and as its last row "Inny: ‹tekst›", a meal by the name typed. ↓ walks
/// the results, Enter in the field picks the first of them (the "Inny" row
/// when nothing matches). Null when closed.
Future<MealToAdd?> pickMealToAdd(BuildContext context) {
  return showDialog<MealToAdd>(
    context: context,
    builder: (dialog) => AlertDialog(
      key: const Key('add-meal-dialog'),
      title: const Text('Dodaj posiłek'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: OwnMealList(
          onPick: (m) => Navigator.of(dialog).pop((own: m, other: null)),
          onOther: (name) => Navigator.of(dialog).pop((own: null, other: name)),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('Anuluj'),
        ),
      ],
    ),
  );
}

/// The own meals with a search over the name, portion, ingredients and tags
/// (`pa_core`'s filter, the phone's and the web's); a click picks one. ↓
/// from the search reaches the rows, Enter picks the first (A30).
class OwnMealList extends ConsumerStatefulWidget {
  const OwnMealList({super.key, required this.onPick, this.onOther});

  final ValueChanged<DietOwnMeal> onPick;

  /// The last row, "Inny: ‹tekst›" (A30): a meal by the name typed. Null
  /// shows no such row.
  final ValueChanged<String>? onOther;

  @override
  ConsumerState<OwnMealList> createState() => _OwnMealListState();
}

class _OwnMealListState extends ConsumerState<OwnMealList> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return ref.watch(ownMealsProvider).when(
          // Keeps what it shows while it reads again (a change notice, ⌘R).
          skipLoadingOnReload: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (all) {
            final onOther = widget.onOther;
            if (all.isEmpty && onOther == null) {
              return const Center(
                child: Text(
                    'Nie masz jeszcze własnych posiłków. Dodaj przepis w Przepisach.'),
              );
            }
            final shown = filterOwnMeals(all, query: _query);
            final typed = _query.trim();
            // The row Enter in the field picks is marked, as in the palette
            // (A30): the first match, else "Inny".
            final enterOnFirst = typed.isNotEmpty && shown.isNotEmpty;
            final enterOnOther =
                typed.isNotEmpty && shown.isEmpty && onOther != null;
            final marked = Theme.of(context).colorScheme.primaryContainer;
            void first() {
              if (shown.isNotEmpty) {
                widget.onPick(shown.first);
              } else if (onOther != null) {
                onOther(typed);
              }
            }

            return Column(
              children: [
                PickerSearch(
                  // Nothing typed: Enter picks nothing (a reflex Enter must
                  // not log the first meal of the list).
                  onEnter: typed.isEmpty ? null : first,
                  child: TextField(
                    key: const Key('own-meal-search'),
                    autofocus: true,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: onOther == null
                          ? 'Szukaj'
                          : 'Szukaj we własnych albo wpisz, co zjadłeś',
                    ),
                    onChanged: (q) => setState(() => _query = q),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: [
                      for (final (i, m) in shown.indexed)
                        ListTile(
                          key: Key('own-meal-${m.id}'),
                          dense: true,
                          selected: enterOnFirst && i == 0,
                          selectedTileColor: marked,
                          title: Text(m.name),
                          subtitle: m.portion.isEmpty ? null : Text(m.portion),
                          trailing: Text('${m.estimate.label} kcal'),
                          onTap: () => widget.onPick(m),
                        ),
                      if (onOther != null)
                        ListTile(
                          key: const Key('own-meal-other'),
                          dense: true,
                          selected: enterOnOther,
                          selectedTileColor: marked,
                          leading: const Icon(Icons.add, size: 18),
                          title: Text(
                            typed.isEmpty ? 'Inny posiłek…' : 'Inny: $typed',
                          ),
                          subtitle: const Text('nazwa i kcal'),
                          onTap: () => onOther(typed),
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
