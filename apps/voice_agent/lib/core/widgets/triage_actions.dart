import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/open_triages_provider.dart';
import 'package:voice_agent/core/widgets/glass.dart';

/// The owner's first line of a triage talk: PA's first question answers it.
const triageStarter = 'Triaż: zajmijmy się tą sprawą.';

/// Opens the talk of [triage]: PA names the matter (a loose task gets one
/// now) and a new thread on it starts with [triageStarter]. With [replace]
/// the current route gives way to the thread (a reminder's tap).
Future<void> openTriageTalk(
  BuildContext context,
  WidgetRef ref,
  Triage triage, {
  bool replace = false,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final router = GoRouter.of(context);
  try {
    final t = triage.matterId.isEmpty
        ? await ref.read(triagePortProvider).talk(triage.id)
        : triage;
    if (t.matterId.isEmpty) throw TriageException('PA nie podało sprawy');
    if (t.matterId != triage.matterId) ref.invalidate(openTriagesProvider);
    final route = '/conversation/new?matter=${t.matterId}';
    if (replace) {
      router.pushReplacement(route, extra: triageStarter);
    } else {
      unawaited(router.push(route, extra: triageStarter));
    }
  } on TriageException catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          e.closed ? 'Ten triaż jest już zamknięty' : 'Triaż: ${e.message}',
        ),
      ),
    );
    ref.read(agendaChangesProvider.notifier).state++;
  }
}

/// Asks for the reason, the owner's words and the day, and puts [triage]
/// off; true when it was put off.
Future<bool> postponeTriage(
  BuildContext context,
  WidgetRef ref,
  Triage triage,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final answer = await showModalBottomSheet<_Postponement>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => TriagePostponeSheet(title: triage.title),
  );
  if (answer == null) return false;
  try {
    await ref
        .read(triagePortProvider)
        .postpone(
          triage.id,
          reason: answer.reason,
          text: answer.text,
          until: answer.until,
        );
    messenger?.showSnackBar(
      SnackBar(
        content: Text('Przełożone na ${_label(answer.until)}: ${triage.title}'),
      ),
    );
    ref.read(agendaChangesProvider.notifier).state++;
    return true;
  } on TriageException catch (e) {
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          e.closed
              ? 'Ten triaż jest już zamknięty'
              : 'Nie przełożono: ${e.message}',
        ),
      ),
    );
    if (e.closed) ref.read(agendaChangesProvider.notifier).state++;
    return false;
  }
}

String _label(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

class _Postponement {
  const _Postponement(this.reason, this.text, this.until);
  final TriageReason reason;
  final String text;
  final DateTime until;
}

/// The sheet of "Przełóż": a reason, optional words, the day.
class TriagePostponeSheet extends StatefulWidget {
  const TriagePostponeSheet({super.key, required this.title, this.clock});

  final String title;

  /// Today's source, for tests.
  final DateTime Function()? clock;

  @override
  State<TriagePostponeSheet> createState() => _TriagePostponeSheetState();
}

class _TriagePostponeSheetState extends State<TriagePostponeSheet> {
  TriageReason? _reason;
  DateTime? _until;
  final _text = TextEditingController();

  DateTime get _today {
    final n = (widget.clock ?? DateTime.now)();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _until ?? _today.add(const Duration(days: 1)),
      firstDate: _today.add(const Duration(days: 1)),
      lastDate: _today.add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _until = picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = {
      'Jutro': 1,
      'Za 3 dni': 3,
      'Za tydzień': 7,
      'Za 2 tygodnie': 14,
    };
    final quick = {
      for (final e in days.entries) e.key: _today.add(Duration(days: e.value)),
    };
    final custom = _until != null && !quick.values.contains(_until);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Przełóż triaż', style: theme.textTheme.titleLarge),
            Text(widget.title, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 16),
            const Text('Dlaczego?'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in TriageReason.values)
                  ChoiceChip(
                    key: Key('triage-reason-${r.wire}'),
                    label: Text(r.label),
                    selected: _reason == r,
                    onSelected: (_) => setState(() => _reason = r),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('triage-postpone-text'),
              controller: _text,
              maxLength: 500,
              decoration: const InputDecoration(
                hintText: 'Swoimi słowami (nieobowiązkowe)',
              ),
            ),
            const Text('Wróćmy do tego'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in quick.entries)
                  ChoiceChip(
                    key: Key('triage-until-${days[e.key]}'),
                    label: Text(e.key),
                    selected: _until == e.value,
                    onSelected: (_) => setState(() => _until = e.value),
                  ),
                ChoiceChip(
                  key: const Key('triage-until-pick'),
                  label: Text(custom ? _label(_until!) : 'Inny dzień…'),
                  selected: custom,
                  onSelected: (_) => _pickDay(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('triage-postpone-send'),
                onPressed: _reason == null || _until == null
                    ? null
                    : () => Navigator.of(
                        context,
                      ).pop(_Postponement(_reason!, _text.text, _until!)),
                child: const Text('Przełóż'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The bar of an open triage on Sprawa and on its thread: why PA took the
/// matter, "Porozmawiaj" (off on the thread itself) and "Przełóż".
class TriageBar extends ConsumerWidget {
  const TriageBar({super.key, required this.matterId, this.talk = true});

  final String matterId;

  /// Show "Porozmawiaj"; the thread of the talk leaves it out.
  final bool talk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(openTriagesProvider).valueOrNull ?? const {};
    final triage = triageOfMatter(open, matterId);
    if (triage == null) return const SizedBox.shrink();
    final now = DateTime.now();
    return GlassCard(
      key: const Key('triage-bar'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          const Icon(Icons.psychology_alt_outlined),
          const SizedBox(width: 12),
          Expanded(child: Text('Triaż · ${triage.why(now)}')),
          if (talk)
            TextButton(
              key: const Key('triage-talk'),
              onPressed: () => openTriageTalk(context, ref, triage),
              child: const Text('Porozmawiaj'),
            ),
          TextButton(
            key: const Key('triage-postpone'),
            onPressed: () => postponeTriage(context, ref, triage),
            child: const Text('Przełóż'),
          ),
        ],
      ),
    );
  }
}
