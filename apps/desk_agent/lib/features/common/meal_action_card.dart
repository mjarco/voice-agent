import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agent_action.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/features/common/meal_correction_dialog.dart';

/// The meals a reply logged, from its `actions` (personal-agent ADR-API-127);
/// other kinds have no card in the desk.
List<AgentAction> mealsLogged(List<AgentAction> actions) => [
      for (final a in actions)
        if (a.kind == AgentActionKind.mealLogged && a.mealId.isNotEmpty) a,
    ];

/// The card of a meal a reply logged (A13 D6, the phone's `MealActionCard`):
/// what was logged, its estimate and what is left, with Popraw (the
/// correction) and Cofnij (the meal removed). Either settles the card — it
/// then says what was done — and has the diet read again.
class MealActionCard extends ConsumerStatefulWidget {
  const MealActionCard({super.key, required this.action});

  final AgentAction action;

  @override
  ConsumerState<MealActionCard> createState() => _MealActionCardState();
}

class _MealActionCardState extends ConsumerState<MealActionCard> {
  bool _busy = false;
  String? _settled;
  String? _error;

  AgentAction get _a => widget.action;

  void _done(String said) {
    ref.read(dietWritesProvider.notifier).state++;
    if (mounted) {
      setState(() {
        _busy = false;
        _settled = said;
        _error = null;
      });
    }
  }

  Future<void> _correct() async {
    final meal = DietMeal(
      id: _a.mealId,
      day: _a.day,
      time: _a.time,
      name: _a.name,
      estimate: DietEstimate(
          kcal: _a.kcal, low: _a.kcalLow, high: _a.kcalHigh, proteinG: _a.proteinG),
    );
    if (await showMealCorrection(context, meal)) _done('Poprawione');
  }

  Future<void> _undo() async {
    setState(() => _busy = true);
    try {
      await ref.read(dietRepositoryProvider).removeMeal(_a.mealId);
      _done('Cofnięte');
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Nie udało się cofnąć: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estimate =
        DietEstimate(kcal: _a.kcal, low: _a.kcalLow, high: _a.kcalHigh);
    final left = _a.leftKcal;
    final warned = _a.warning.isNotEmpty;
    final settled = _settled;
    return Card(
      key: Key('meal-action-${_a.mealId}'),
      margin: const EdgeInsets.only(top: 6, bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('✓ ${_a.name}${_a.time.isEmpty ? '' : ' · ${_a.time}'}',
                style: theme.textTheme.titleSmall),
            Text(
              '${estimate.label} kcal${left == null ? '' : ' · zostało $left'}',
              style: TextStyle(color: warned ? theme.colorScheme.tertiary : null),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            Align(
              alignment: Alignment.centerRight,
              child: settled != null
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                      child: Text(settled,
                          key: Key('meal-action-settled-${_a.mealId}'),
                          style: theme.textTheme.labelLarge
                              ?.copyWith(color: theme.colorScheme.outline)),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          key: Key('meal-action-correct-${_a.mealId}'),
                          onPressed: _busy ? null : _correct,
                          child: const Text('Popraw'),
                        ),
                        TextButton(
                          key: Key('meal-action-undo-${_a.mealId}'),
                          onPressed: _busy ? null : _undo,
                          child: const Text('Cofnij'),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
