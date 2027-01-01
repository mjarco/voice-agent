import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:voice_agent/core/providers/commitment_changes.dart';

/// "Not done" in the owner's words, as desk-agent says it (Z11, ADR-CORE-165
/// of personal-agent): "Pomiń" drops the day of a repeating task, "Nie dziś"
/// asks a one-off for another day, "Odpuszczam" ends a someday task.
String notDoneWord(RoutineKind kind, {String? day, DateTime? now}) =>
    switch (kind) {
      RoutineKind.recurring => 'Pomiń',
      RoutineKind.oneOff =>
        (day ?? '').compareTo(_wire(now ?? DateTime.now())) > 0
            ? 'Przełóż'
            : 'Nie dziś',
      RoutineKind.someday => 'Odpuszczam',
    };

IconData notDoneIcon(RoutineKind kind) => switch (kind) {
  RoutineKind.recurring => Icons.skip_next,
  RoutineKind.oneOff => Icons.edit_calendar_outlined,
  RoutineKind.someday => Icons.do_not_disturb_on_outlined,
};

/// Drops [day] of a repeating task at once, with no question: the swipe. True
/// when it was stored.
Future<bool> skipDay(
  BuildContext context, {
  required String id,
  required String name,
  required String? day,
}) => _store(
  ProviderScope.containerOf(context, listen: false),
  ScaffoldMessenger.maybeOf(context),
  id,
  name,
  RoutineKind.recurring,
  day,
  const _Skip(),
);

/// Asks why, and a one-off for its new day, and stores the answer with a
/// "Cofnij"; true when it was stored.
Future<bool> askNotDone(
  BuildContext context, {
  required String id,
  required String name,
  required RoutineKind kind,
  String? day,
  DateTime Function() clock = DateTime.now,
}) async {
  // Taken before the question: the row may be gone by the answer, as the list
  // is read again when personal-agent says something changed.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final answer = await showModalBottomSheet<_Answer>(
    context: context,
    // Over the floating tab bar, which would cover the sheet's buttons.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) =>
        NotDoneSheet(name: name, kind: kind, day: day, clock: clock),
  );
  if (answer == null) return false;
  return _store(container, messenger, id, name, kind, day, answer);
}

Future<bool> _store(
  ProviderContainer container,
  ScaffoldMessengerState? messenger,
  String id,
  String name,
  RoutineKind kind,
  String? day,
  _Answer answer,
) async {
  final port = container.read(commitmentPortProvider);
  final of = kind == RoutineKind.recurring ? day : null;
  final (said, call, undo) = switch (answer) {
    _Skip(:final why) => (
      kind == RoutineKind.recurring ? 'Pominięte' : 'Odpuszczone',
      () => port.skip(id, day: of, why: why),
      () => port.unskip(id, day: of),
    ),
    _Postpone(:final to, :final why) => (
      'Przełożone na ${_short(to)}',
      () => port.postpone(id, _wire(to), why: why),
      () => port.undoPostpone(id),
    ),
  };
  var stored = false;
  try {
    await call();
    stored = true;
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$said: $name'),
          persist: false,
          duration: const Duration(seconds: 10),
          action: SnackBarAction(
            key: const Key('not-done-undo'),
            label: 'Cofnij',
            onPressed: () async {
              try {
                await undo();
              } on CommitmentException catch (e) {
                messenger.showSnackBar(SnackBar(content: Text(e.message)));
              }
              commitmentChanged(container);
            },
          ),
        ),
      );
  } on CommitmentException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
  }
  commitmentChanged(container);
  return stored;
}

sealed class _Answer {
  const _Answer();
}

class _Skip extends _Answer {
  const _Skip([this.why = NotDoneWhy.none]);
  final NotDoneWhy why;
}

class _Postpone extends _Answer {
  const _Postpone(this.to, this.why);
  final DateTime to;
  final NotDoneWhy why;
}

String _wire(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _short(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

/// The reasons, none needed, and what to do: another day for a one-off, or
/// the end of it.
class NotDoneSheet extends StatefulWidget {
  const NotDoneSheet({
    super.key,
    required this.name,
    required this.kind,
    this.day,
    this.clock = DateTime.now,
  });

  final String name;
  final RoutineKind kind;

  /// The day it is due, `YYYY-MM-DD`.
  final String? day;
  final DateTime Function() clock;

  @override
  State<NotDoneSheet> createState() => _NotDoneSheetState();
}

class _NotDoneSheetState extends State<NotDoneSheet> {
  final _text = TextEditingController();
  NotDoneReason? _reason;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  DateTime get _today {
    final n = widget.clock();
    return DateTime(n.year, n.month, n.day);
  }

  NotDoneWhy get _why => NotDoneWhy(
    _reason,
    _reason == NotDoneReason.other ? _text.text.trim() : '',
  );

  void _letGo() => Navigator.of(context).pop(_Skip(_why));

  void _postpone(DateTime to) => Navigator.of(context).pop(_Postpone(to, _why));

  /// After today, and after the day it is on.
  Future<void> _pick() async {
    final due = DateTime.tryParse(widget.day ?? '');
    final last = due != null && due.isAfter(_today) ? due : _today;
    final from = DateTime(last.year, last.month, last.day + 1);
    final to = await showDatePicker(
      context: context,
      initialDate: from,
      firstDate: from,
      lastDate: DateTime(from.year + 2, from.month, from.day),
    );
    if (to != null && mounted) _postpone(to);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final oneOff = widget.kind == RoutineKind.oneOff;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                notDoneWord(widget.kind, day: widget.day, now: _today),
                style: theme.textTheme.titleLarge,
              ),
              Text(widget.name),
              const SizedBox(height: 16),
              Text('Dlaczego? (nieobowiązkowe)', style: small),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in NotDoneReason.values)
                    ChoiceChip(
                      key: Key('not-done-reason-${r.wire}'),
                      label: Text(r.label),
                      selected: _reason == r,
                      // Tapped again, none.
                      onSelected: (on) =>
                          setState(() => _reason = on ? r : null),
                    ),
                ],
              ),
              if (_reason == NotDoneReason.other)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextField(
                    key: const Key('not-done-text'),
                    controller: _text,
                    maxLength: 500,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Swoimi słowami (nieobowiązkowe)',
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              if (oneOff) ...[
                Text('Zrobię to', style: small),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (n, label) in const [
                      (1, 'Jutro'),
                      (3, 'Za 3 dni'),
                      (7, 'Za tydzień'),
                    ])
                      if (DateTime(_today.year, _today.month, _today.day + n)
                          case final to
                          when _wire(to).compareTo(widget.day ?? '') > 0)
                        FilledButton.tonal(
                          key: Key('not-done-in-$n'),
                          onPressed: () => _postpone(to),
                          child: Text(label),
                        ),
                    OutlinedButton(
                      key: const Key('not-done-pick'),
                      onPressed: _pick,
                      child: const Text('Inny dzień…'),
                    ),
                  ],
                ),
                const Divider(height: 32),
              ],
              Row(
                children: [
                  OutlinedButton(
                    key: const Key('not-done-skip'),
                    onPressed: _letGo,
                    child: Text(
                      widget.kind == RoutineKind.recurring
                          ? 'Pomiń'
                          : 'Odpuszczam',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.kind == RoutineKind.recurring
                          ? 'tylko ten dzień'
                          : 'kończy zadanie na dobre',
                      style: small,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
