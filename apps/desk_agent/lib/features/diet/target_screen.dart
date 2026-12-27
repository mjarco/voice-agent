import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';

/// Cel — the daily target (A13 D5): the one in force with its protein and
/// reserve, those set for a later day, the earlier ones; Zmień cel sets a new
/// one from a day on (`POST /diet/targets`; PA keeps the history). Pushed
/// from Jedzenie.
class TargetScreen extends ConsumerWidget {
  const TargetScreen({super.key});

  // ⌘R reads the targets again (A29).
  @override
  Widget build(BuildContext context, WidgetRef ref) => ShortcutScope(
    onRefresh: () => ref.invalidate(dietTargetsProvider),
    child: _page(context, ref),
  );

  Widget _page(BuildContext context, WidgetRef ref) {
    final targets = ref.watch(dietTargetsProvider);
    final n = ref.watch(dietClockProvider)();
    final today = dayKey(n);
    return Scaffold(
      appBar: AppBar(title: const Text('Cel')),
      body: targets.when(
        // Keeps what it shows while it reads again (a change notice, ⌘R).
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => SectionError(
          message: '$e',
          onRetry: () => ref.invalidate(dietTargetsProvider),
        ),
        data: (all) {
          final current =
              all.where((t) => t.from.compareTo(today) <= 0).firstOrNull;
          final later = [
            for (final t in all)
              if (t.from.compareTo(today) > 0) t,
          ];
          final earlier = [
            for (final t in all)
              if (t != current && t.from.compareTo(today) <= 0) t,
          ];
          final theme = Theme.of(context);
          return ListView(
            key: const Key('target-list'),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            children: [
              Card(
                child: ListTile(
                  key: const Key('target-current'),
                  title: Text(current == null
                      ? 'Nie masz celu. Ustaw go, a pokażę, ile zostało.'
                      : 'od ${dayLabel(parseDay(current.from))}   ${current.range}'),
                  subtitle: current == null ? null : Text(_details(current)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    key: const Key('target-change'),
                    onPressed: () async {
                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (_) => TargetDialog(current: current, today: n),
                      );
                      if (saved == true && context.mounted) {
                        dietChanged(ref);
                      }
                    },
                    child: Text(current == null ? 'Ustaw cel' : 'Zmień cel'),
                  ),
                ),
              ),
              if (later.isNotEmpty)
                SectionCard(
                  icon: Icons.event_outlined,
                  title: 'Zaplanowane',
                  children: [
                    for (final t in later)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            'od ${dayLabel(parseDay(t.from))}   ${t.range}'),
                        subtitle: Text(_details(t)),
                      ),
                  ],
                ),
              if (earlier.isNotEmpty)
                SectionCard(
                  icon: Icons.history,
                  title: 'Wcześniej',
                  children: [
                    for (final t in earlier)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            'od ${dayLabel(parseDay(t.from))}   ${t.range}',
                            style: theme.textTheme.bodyMedium),
                        subtitle: Text(_details(t)),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  static String _details(DietTarget t) => [
        if (t.proteinMin != null) 'białko ${t.proteinMin} g',
        t.reserveKcal > 0
            ? 'ostrzegaj poniżej ${t.reserveKcal} kcal'
            : 'bez ostrzeżenia',
      ].join(' · ');
}

/// A new target from a day on: kcal from–to, protein (empty: none), the
/// reserve the warning is given below (0: never) — the phone's fields — and
/// the day it starts, the web's (today by default). True when saved.
class TargetDialog extends ConsumerStatefulWidget {
  const TargetDialog({super.key, required this.current, required this.today});

  final DietTarget? current;
  final DateTime today;

  @override
  ConsumerState<TargetDialog> createState() => _TargetDialogState();
}

class _TargetDialogState extends ConsumerState<TargetDialog> {
  late final _min =
      TextEditingController(text: '${widget.current?.kcalMin ?? ''}');
  late final _max =
      TextEditingController(text: '${widget.current?.kcalMax ?? ''}');
  late final _protein =
      TextEditingController(text: '${widget.current?.proteinMin ?? ''}');
  late final _reserve =
      TextEditingController(text: '${widget.current?.reserveKcal ?? 600}');
  late DateTime _from =
      DateTime(widget.today.year, widget.today.month, widget.today.day);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_min, _max, _protein, _reserve]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDay() async {
    final today =
        DateTime(widget.today.year, widget.today.month, widget.today.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _from,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _from = picked);
  }

  Future<void> _save() async {
    final max = int.tryParse(_max.text.trim());
    final min = int.tryParse(_min.text.trim()) ?? max;
    final proteinText = _protein.text.trim();
    final protein = int.tryParse(proteinText);
    final reserveText = _reserve.text.trim();
    final reserve = int.tryParse(reserveText);
    if (max == null || min == null || max <= 0 || min > max) {
      setState(() => _error = 'Zakres kcal: od ≤ do');
      return;
    }
    if ((proteinText.isNotEmpty && protein == null) ||
        (reserveText.isNotEmpty && reserve == null)) {
      setState(() => _error = 'Białko i zapas jako liczby');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(dietRepositoryProvider).setTarget(
            kcalMin: min,
            kcalMax: max,
            proteinMin: protein,
            reserveKcal: reserve,
            from: dayKey(_from),
          );
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _busy = false;
        });
      }
    }
  }

  Widget _field(TextEditingController c, String label, Key key) => TextField(
        key: key,
        controller: c,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nowy cel'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: _field(_min, 'kcal od', const Key('target-min'))),
              const SizedBox(width: 12),
              Expanded(child: _field(_max, 'kcal do', const Key('target-max'))),
            ]),
            _field(_protein, 'białko, g (puste: bez)',
                const Key('target-protein')),
            _field(_reserve, 'ostrzegaj poniżej, kcal (0: nigdy)',
                const Key('target-reserve')),
            const SizedBox(height: 8),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('od ${dayLabel(_from, today: widget.today)}'),
              const SizedBox(width: 8),
              TextButton(
                key: const Key('target-from'),
                onPressed: _pickDay,
                child: const Text('Zmień dzień'),
              ),
            ]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    key: const Key('target-error'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('target-save'),
          onPressed: _busy ? null : _save,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}
