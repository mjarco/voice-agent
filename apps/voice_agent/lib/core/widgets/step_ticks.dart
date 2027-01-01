import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:voice_agent/core/providers/commitment_changes.dart';

/// The steps of a commitment to tick (ADR-CORE-163 of personal-agent), each
/// with its recipe to open. All ticked do not close the commitment. A step
/// without an id (an older server), or on one that is over or paused
/// ([canTick] false), is only shown.
class StepTicks extends ConsumerStatefulWidget {
  const StepTicks({
    super.key,
    required this.commitmentId,
    required this.steps,
    required this.canTick,
    this.day,
  });

  final String commitmentId;
  final List<RoutineStep> steps;
  final bool canTick;

  /// The occurrence of a recurring one they are ticked for; null for another.
  final String? day;

  @override
  ConsumerState<StepTicks> createState() => _StepTicksState();
}

class _StepTicksState extends ConsumerState<StepTicks> {
  /// Ticks shown before the server's answer is read, by step: a read already
  /// running may still bring the state before them.
  final Map<String, bool> _said = {};
  final Set<String> _busy = {};

  @override
  void didUpdateWidget(StepTicks old) {
    super.didUpdateWidget(old);
    if (old.day != widget.day || old.commitmentId != widget.commitmentId) {
      _said.clear();
      return;
    }
    for (final s in widget.steps) {
      if (!_busy.contains(s.id) && _said[s.id] == s.done) _said.remove(s.id);
    }
  }

  Future<void> _tick(RoutineStep step, bool done) async {
    final id = step.id!;
    if (_busy.contains(id)) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy.add(id);
      _said[id] = done;
    });
    var failed = false;
    try {
      await ref
          .read(commitmentPortProvider)
          .tickStep(widget.commitmentId, id, done: done, day: widget.day);
    } on CommitmentException catch (e) {
      failed = true;
      messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    }
    if (mounted) {
      setState(() {
        _busy.remove(id);
        if (failed) _said.remove(id);
      });
    }
    commitmentChanged(container);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in widget.steps.indexed)
          _row(theme, i, s, _said[s.id] ?? s.done),
      ],
    );
  }

  Widget _row(ThemeData theme, int i, RoutineStep s, bool done) {
    final tick = widget.canTick && s.id != null
        ? () => unawaited(_tick(s, !done))
        : null;
    return ListTile(
      key: Key('step-$i'),
      dense: true,
      onTap: tick,
      leading: s.id == null
          ? const Icon(Icons.subdirectory_arrow_right, size: 16)
          : Checkbox(
              key: Key('step-tick-$i'),
              value: done,
              onChanged: tick == null ? null : (_) => tick(),
            ),
      title: Text(
        s.text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: done ? theme.colorScheme.onSurfaceVariant : null,
          decoration: done ? TextDecoration.lineThrough : null,
        ),
      ),
      trailing: switch (s.recipe) {
        final r? => IconButton(
          key: Key('step-recipe-$i'),
          icon: const Icon(Icons.menu_book_outlined),
          tooltip: 'Przepis: ${r.name}',
          onPressed: () => context.push('/diet/own-meals/${r.id}'),
        ),
        null => null,
      },
    );
  }
}
