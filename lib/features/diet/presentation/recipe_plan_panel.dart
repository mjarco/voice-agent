import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/features/diet/domain/diet_models.dart';
import 'package:voice_agent/features/diet/presentation/diet_days.dart';
import 'package:voice_agent/features/diet/presentation/diet_providers.dart';

/// A recipe's actions and its plans (assignment 2026-12-08-va-recipes, VA-2),
/// as the web UI's Plan (D6–D8 of 2026-12-08-own-meal-recipes): chips of
/// today and the [days] after it, the next mealtime's day chosen; one
/// mealtime for all; one plan per day, one at a time, so a refusal names its
/// day; one Cofnij takes them all off. Under it, the recipe's coming plans,
/// each with a remove.
class RecipePlanPanel extends ConsumerStatefulWidget {
  const RecipePlanPanel({super.key, required this.meal, required this.onEat, this.now});

  final DietOwnMeal meal;
  final VoidCallback onEat;

  /// The clock, for tests; the real one when null.
  final DateTime Function()? now;

  /// Days after today the chips reach: a week with today.
  static const days = 6;

  @override
  ConsumerState<RecipePlanPanel> createState() => _RecipePlanPanelState();
}

class _RecipePlanPanelState extends ConsumerState<RecipePlanPanel> {
  bool _open = false;
  bool _busy = false;
  final _chosen = <String>{};
  String _slot = 'lunch';
  List<DietMenuEntry> _plans = const [];

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  DateTime get _today {
    final n = _now;
    return DateTime(n.year, n.month, n.day);
  }

  List<DateTime> get _week => [for (var i = 0; i <= RecipePlanPanel.days; i++) _today.add(Duration(days: i))];

  @override
  void initState() {
    super.initState();
    unawaited(_loadPlans());
  }

  /// The plans are a hint: the recipe stands without them.
  Future<void> _loadPlans() async {
    try {
      final all = await ref
          .read(dietRepositoryProvider)
          .menu(dayKey(_today), dayKey(_today.add(const Duration(days: RecipePlanPanel.days))));
      final mine = [for (final e in all) if (e.ownMealId == widget.meal.id && !e.eaten) e]
        ..sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : slotOrder(a.slot).compareTo(slotOrder(b.slot)));
      if (mounted) setState(() => _plans = mine);
    } on Object {
      return;
    }
  }

  String _dayName(String key) {
    final d = parseDay(key);
    final diff = d.difference(_today).inDays;
    if (diff == 0) return 'dziś';
    if (diff == 1) return 'jutro';
    return dayLabel(d);
  }

  void _toggle() => setState(() {
        _open = !_open;
        if (_open) {
          final (day, slot) = nextMealtime(_now);
          _chosen
            ..clear()
            ..add(dayKey(day));
          _slot = slot;
        }
      });

  void _changed() => ref.read(dietChangedProvider.notifier).state++;

  Future<void> _plan() async {
    final repo = ref.read(dietRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final days = _chosen.toList()..sort();
    final slot = _slot;
    setState(() => _busy = true);
    final made = <DietMenuEntry>[];
    final failed = <String>[];
    for (final day in days) {
      try {
        made.add(await repo.planOwnMeal(day: day, slot: slot, ownMealId: widget.meal.id));
      } on Object catch (e) {
        failed.add('${_dayName(day)}: $e');
      }
    }
    if (made.isNotEmpty) _changed();
    if (mounted) {
      setState(() {
        _busy = false;
        _open = false;
      });
    }
    final parts = [
      if (made.isNotEmpty)
        'Zaplanowane: ${widget.meal.name} · ${slotLabel(slot)}, ${made.map((e) => _dayName(e.day)).join(', ')}',
      if (failed.isNotEmpty) 'Nie zaplanowane: ${failed.join('; ')}',
    ];
    // A message waiting in the queue would show its own Cofnij first, for
    // an earlier plan (seen on the Pixel, D8): this one replaces them all.
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(parts.join(' · ')),
        duration: const Duration(seconds: 10),
        action: made.isEmpty
            ? null
            : SnackBarAction(label: 'Cofnij', onPressed: () => _unplan(made, messenger)),
      ));
    if (mounted) await _loadPlans();
  }

  /// Takes [entries] off the menu: one remove, or the Undo of a plan on
  /// several days. The messenger outlives the page; the plans are read
  /// again only while it is open.
  Future<void> _unplan(List<DietMenuEntry> entries, ScaffoldMessengerState messenger) async {
    final repo = ref.read(dietRepositoryProvider);
    try {
      for (final e in entries) {
        await repo.unplan(e.id);
      }
      messenger
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('Zdjęte z jadłospisu')));
    } on Object catch (e) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('$e')));
    }
    if (!mounted) return;
    _changed();
    await _loadPlans();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = _chosen.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilledButton.tonalIcon(
              key: const Key('recipe-plan-open'),
              onPressed: _toggle,
              icon: const Icon(Icons.event),
              label: const Text('Zaplanuj'),
            ),
            OutlinedButton.icon(
              key: const Key('recipe-eat'),
              onPressed: widget.onEat,
              icon: const Icon(Icons.restaurant),
              label: const Text('Zjedzone teraz'),
            ),
          ],
        ),
        if (_open)
          GlassCard(
            key: const Key('recipe-plan-form'),
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    for (final d in _week)
                      FilterChip(
                        key: Key('recipe-plan-day-${dayKey(d)}'),
                        label: Text(_dayName(dayKey(d))),
                        selected: _chosen.contains(dayKey(d)),
                        onSelected: (on) => setState(() => on ? _chosen.add(dayKey(d)) : _chosen.remove(dayKey(d))),
                      ),
                  ],
                ),
                DropdownButton<String>(
                  key: const Key('recipe-plan-slot'),
                  value: _slot,
                  isExpanded: true,
                  items: [
                    for (final (slot, label) in dietSlots) DropdownMenuItem(value: slot, child: Text(label)),
                  ],
                  onChanged: (v) => setState(() => _slot = v ?? _slot),
                ),
                Row(
                  children: [
                    FilledButton(
                      key: const Key('recipe-plan-submit'),
                      onPressed: n == 0 || _busy ? null : _plan,
                      child: Text(n > 1 ? 'Zaplanuj na $n dni' : 'Zaplanuj'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(onPressed: _toggle, child: const Text('Anuluj')),
                  ],
                ),
              ],
            ),
          ),
        if (_plans.isNotEmpty)
          Padding(
            key: const Key('recipe-plans'),
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('W jadłospisie:', style: theme.textTheme.bodyMedium),
                for (final e in _plans)
                  InputChip(
                    key: Key('recipe-plan-${e.id}'),
                    label: Text('${_dayName(e.day)}, ${slotLabel(e.slot)}'),
                    deleteButtonTooltipMessage: 'Zdejmij z jadłospisu',
                    onDeleted: () => _unplan([e], ScaffoldMessenger.of(context)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
