import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/open_triages_provider.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/core/widgets/progress.dart';

/// The owner's first line of a triage talk: PA's first question answers it.
const triageStarter = 'Triaż: zajmijmy się tą sprawą.';

/// Opens the talk of [triage]: PA names the matter (a loose task gets one
/// now) and a new thread on it starts with [triageStarter]; true when the
/// thread opened. With [fromReminder] the thread opens over Dziś, so Back
/// lands there (a reminder's tap leaves no other route), and PA gets [wait]
/// to name the matter.
Future<bool> openTriageTalk(
  BuildContext context,
  WidgetRef ref,
  Triage triage, {
  bool fromReminder = false,
  Duration? wait,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final router = GoRouter.of(context);
  final port = ref.read(triagePortProvider);
  try {
    var t = triage;
    if (t.matterId.isEmpty) {
      final talk = port.talk(triage.id);
      t = await (wait == null ? talk : talk.timeout(wait));
    }
    if (t.matterId.isEmpty) throw TriageException('PA nie podało sprawy');
    if (t.matterId != triage.matterId) ref.invalidate(openTriagesProvider);
    final route = '/conversation/new?matter=${t.matterId}';
    if (fromReminder) router.go('/today');
    unawaited(router.push(route, extra: triageStarter));
    return true;
  } on Object catch (e) {
    final text = switch (e) {
      TriageException(closed: true) => 'Ten triaż jest już zamknięty',
      TriageException(:final message) => 'Triaż: $message',
      _ => 'Triaż: PA nie odpowiada',
    };
    messenger?.showSnackBar(SnackBar(content: Text(text)));
    ref.read(agendaChangesProvider.notifier).state++;
    return false;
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
    // Over the floating tab bar, which would cover the sheet's button.
    useRootNavigator: true,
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

/// "To się ruszyło": asks what was done already and answers [triage] with
/// it. PA keeps the sentence on the triage's subject and closes the triage.
Future<void> triageMoved(BuildContext context, WidgetRef ref, Triage triage) {
  final port = ref.read(triagePortProvider);
  return sayWhatMoved(
    context,
    ref,
    title: triage.title,
    type: false,
    keep: (text) async {
      await port.moved(triage.id, text);
      return null;
    },
  );
}

/// "Odpuszczam": an ordinary answer for an idea. Asks why, which may stay
/// empty, and lets the subject go: PA archives the task or closes the matter,
/// and closes [triage].
Future<void> letTriageGo(
  BuildContext context,
  WidgetRef ref,
  Triage triage,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final port = ref.read(triagePortProvider);
  // The bar may be gone by the time PA answers.
  final container = ProviderScope.containerOf(context, listen: false);
  final why = await showModalBottomSheet<String>(
    context: context,
    // Over the floating tab bar, which would cover the sheet's button.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LetGoSheet(triage: triage),
  );
  if (why == null) return;
  var said = 'Odpuszczone: ${triage.title}';
  try {
    await port.letGo(triage.id, why);
  } on TriageException catch (e) {
    said = e.closed
        ? 'Ten triaż jest już zamknięty'
        : 'Nie odpuszczono: ${e.message}';
  }
  messenger?.showSnackBar(SnackBar(content: Text(said)));
  container.read(progressChangesProvider.notifier).state++;
  container.read(agendaChangesProvider.notifier).state++;
}

class _LetGoSheet extends StatefulWidget {
  const _LetGoSheet({required this.triage});

  final Triage triage;

  @override
  State<_LetGoSheet> createState() => _LetGoSheetState();
}

class _LetGoSheetState extends State<_LetGoSheet> {
  final _why = TextEditingController();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
            Text('Odpuszczasz?', style: theme.textTheme.titleLarge),
            Text(widget.triage.title),
            const SizedBox(height: 8),
            Text(
              widget.triage.subjectKind == 'matter'
                  ? 'Sprawa się zamknie. Możesz ją potem otworzyć.'
                  // PA does not bring back what is archived.
                  : 'Trafi do archiwum na stałe.',
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('let-go-text'),
              controller: _why,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Dlaczego (nieobowiązkowe)',
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('let-go-send'),
                onPressed: () => Navigator.of(context).pop(_why.text.trim()),
                child: const Text('Odpuszczam'),
              ),
            ),
          ],
        ),
      ),
    );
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

/// The date [n] calendar days after [day]; not n×24 h, which a day of 23 or
/// 25 hours (the clock change) would land on the wrong date.
DateTime calendarDaysAfter(DateTime day, int n) =>
    DateTime(day.year, day.month, day.day + n);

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

  DateTime _inDays(int n) => calendarDaysAfter(_today, n);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _until ?? _inDays(1),
      firstDate: _inDays(1),
      lastDate: _inDays(365),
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
      for (final e in days.entries) e.key: _inDays(e.value),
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
/// matter, "Porozmawiaj" (off on the thread itself), "To się ruszyło" and
/// "Przełóż".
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.psychology_alt_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  [
                    'Triaż',
                    triage.why(now),
                    if (triage.question.isNotEmpty) triage.question,
                  ].join(' · '),
                ),
              ),
            ],
          ),
          Wrap(
            children: [
              if (talk)
                TextButton(
                  key: const Key('triage-talk'),
                  onPressed: () => openTriageTalk(context, ref, triage),
                  child: const Text('Porozmawiaj'),
                ),
              if (ref.watch(progressKnownProvider).valueOrNull ?? true)
              TextButton(
                key: const Key('triage-moved'),
                onPressed: () => triageMoved(context, ref, triage),
                child: const Text('To się ruszyło'),
              ),
              if (triage.canLetGo)
                TextButton(
                  key: const Key('triage-let-go'),
                  onPressed: () => letTriageGo(context, ref, triage),
                  child: const Text('Odpuszczam'),
                ),
              TextButton(
                key: const Key('triage-postpone'),
                onPressed: () => postponeTriage(context, ref, triage),
                child: const Text('Przełóż'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
