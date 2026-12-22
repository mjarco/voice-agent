import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/core/diet_writes.dart';

final _hhmm = RegExp(r'^\d{1,2}:\d{2}$');

/// "8:05" → "08:05"; the hour as PA reads it.
String _padTime(String t) => t.padLeft(5, '0');

/// The correction of a meal, the phone's sheet as a dialog (A13 D1; in
/// `common` for the card under a reply, D6): kcal with its range, protein and
/// the hour; it sends only what changed. Usuń removes the meal. True when the
/// meal was changed or removed.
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

