import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';

import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/common/progress.dart';

/// The owner's first line of a triage talk, as the phone sends it: PA's first
/// question answers it.
const triageStarter = 'Triaż: zajmijmy się tą sprawą.';

/// "Porozmawiaj": PA names the matter (a loose task gets one now), then the
/// matter's page opens beside the rail with the talk in its own chat box,
/// begun by [triageStarter] (A34 D2; Rozmowy held it since A9). Back
/// returns to the row, and its triage is read again.
Future<void> openTriageTalk(
  BuildContext context,
  WidgetRef ref,
  Triage triage,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  // The row may be gone when the page closes: the container outlives it.
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    var t = triage;
    if (t.matterId.isEmpty) t = await ref.read(deskTriagePortProvider).talk(t.id);
    if (t.matterId.isEmpty) throw TriageException('PA nie podało sprawy');
    requestPage(
      ref,
      MatterPageRequest(
        t.matterId,
        startTalk: triageStarter,
        onClosed: () => container.invalidate(openTriagesProvider),
      ),
    );
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(_triageError(e))));
    ref.invalidate(openTriagesProvider);
  }
}

/// "Przełóż": asks why, the owner's words and until when, and puts [triage]
/// off. True when it was put off.
Future<bool> postponeTriage(
  BuildContext context,
  WidgetRef ref,
  Triage triage,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final port = ref.read(deskTriagePortProvider);
  // The row may be gone when the answer comes back.
  final container = ProviderScope.containerOf(context, listen: false);
  final answer = await showDialog<TriagePostponement>(
    context: context,
    builder: (_) => TriagePostponeDialog(title: triage.title),
  );
  if (answer == null) return false;
  try {
    await port.postpone(
          triage.id,
          reason: answer.reason,
          text: answer.text,
          until: answer.until,
        );
    messenger?.showSnackBar(SnackBar(
        content:
            Text('Przełożone na ${dayLabel(answer.until)}: ${triage.title}')));
    container.invalidate(openTriagesProvider);
    return true;
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(_triageError(e))));
    container.invalidate(openTriagesProvider);
    return false;
  }
}

/// "To się ruszyło": asks what was done already and answers [triage] with it.
/// PA keeps the sentence on the triage's subject and closes the triage. True
/// when it was kept.
Future<bool> triageMoved(
  BuildContext context,
  WidgetRef ref,
  Triage triage,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final port = ref.read(deskTriagePortProvider);
  // The row may be gone when the answer comes back.
  final container = ProviderScope.containerOf(context, listen: false);
  final kept = await askWhatMoved(
    context,
    triage.title,
    onSave: (text) async {
      try {
        await port.moved(triage.id, text);
        return null;
      } on Object catch (e) {
        return _triageError(e);
      }
    },
  );
  if (!kept) {
    container.invalidate(openTriagesProvider);
    return false;
  }
  container.read(progressChangesProvider.notifier).state++;
    messenger?.showSnackBar(
      SnackBar(content: Text('Zapisane, triaż zamknięty: ${triage.title}')),
    );
  return true;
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
  final port = ref.read(deskTriagePortProvider);
  final container = ProviderScope.containerOf(context, listen: false);
  final why = await showDialog<String>(
    context: context,
    builder: (_) => _LetGoDialog(triage: triage),
  );
  if (why == null) return;
  try {
    await port.letGo(triage.id, why);
    messenger?.showSnackBar(
      SnackBar(content: Text('Odpuszczone: ${triage.title}')),
    );
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(_triageError(e))));
  }
  container.read(progressChangesProvider.notifier).state++;
}

class _LetGoDialog extends StatefulWidget {
  const _LetGoDialog({required this.triage});

  final Triage triage;

  @override
  State<_LetGoDialog> createState() => _LetGoDialogState();
}

class _LetGoDialogState extends State<_LetGoDialog> {
  final _why = TextEditingController();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  void _letGo() => Navigator.of(context).pop(_why.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Odpuszczasz?'),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
            autofocus: true,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _letGo(),
            decoration: const InputDecoration(
              hintText: 'Dlaczego (nieobowiązkowe)',
              counterText: '',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Anuluj'),
      ),
      FilledButton(
        key: const Key('let-go-send'),
        onPressed: _letGo,
        child: const Text('Odpuszczam'),
      ),
    ],
  );
}

String _triageError(Object e) => switch (e) {
      TriageException(unsupported: true) =>
        'Ten personal-agent jest starszy i nie zna tej odpowiedzi',
      TriageException(closed: true) => 'Ten triaż jest już zamknięty',
      TriageException(:final message) => 'Triaż: $message',
      _ => 'Triaż: PA nie odpowiada',
    };

/// DD.MM.
String dayLabel(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

class TriagePostponement {
  const TriagePostponement(this.reason, this.text, this.until);
  final TriageReason reason;
  final String text;
  final DateTime until;
}

/// The date [n] calendar days after [day] (not n×24 h, which the clock change
/// would land on the wrong date).
DateTime calendarDaysAfter(DateTime day, int n) =>
    DateTime(day.year, day.month, day.day + n);

/// The dialog of "Przełóż": a reason, optional words, the day. The phone's
/// sheet, as a dialog for the desk.
class TriagePostponeDialog extends StatefulWidget {
  const TriagePostponeDialog({super.key, required this.title, this.clock});

  final String title;

  /// Today's source, for tests.
  final DateTime Function()? clock;

  @override
  State<TriagePostponeDialog> createState() => _TriagePostponeDialogState();
}

class _TriagePostponeDialogState extends State<TriagePostponeDialog> {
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
      initialDate: _until ?? calendarDaysAfter(_today, 1),
      firstDate: calendarDaysAfter(_today, 1),
      lastDate: calendarDaysAfter(_today, 365),
    );
    if (picked != null) setState(() => _until = picked);
  }

  @override
  Widget build(BuildContext context) {
    const days = {'Jutro': 1, 'Za 3 dni': 3, 'Za tydzień': 7, 'Za 2 tygodnie': 14};
    final quick = {
      for (final e in days.entries) e.key: calendarDaysAfter(_today, e.value),
    };
    final custom = _until != null && !quick.values.contains(_until);
    return AlertDialog(
      title: const Text('Przełóż triaż'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title),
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
                    hintText: 'Swoimi słowami (nieobowiązkowe)'),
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
                    label: Text(custom ? dayLabel(_until!) : 'Inny dzień…'),
                    selected: custom,
                    onSelected: (_) => _pickDay(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('triage-postpone-send'),
          onPressed: _reason == null || _until == null
              ? null
              : () => Navigator.of(context)
                  .pop(TriagePostponement(_reason!, _text.text, _until!)),
          child: const Text('Przełóż'),
        ),
      ],
    );
  }
}

/// The answers of an open triage on a row: "Porozmawiaj", "To się ruszyło"
/// and "Przełóż", with why PA took it. [onChanged] refreshes the row's section.
class TriageButtons extends ConsumerWidget {
  const TriageButtons({super.key, required this.triage, this.onChanged});

  final Triage triage;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 56, bottom: 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(
              [
                'Triaż: ${triage.why(DateTime.now())}',
                if (triage.question.isNotEmpty) triage.question,
              ].join(' · '),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.tertiary)),
          TextButton.icon(
            key: Key('triage-talk-${triage.id}'),
            onPressed: () => openTriageTalk(context, ref, triage),
            icon: const Icon(Icons.forum_outlined, size: 18),
            label: const Text('Porozmawiaj'),
          ),
          if (ref.watch(progressKnownProvider).valueOrNull ?? true)
          TextButton.icon(
            key: Key('triage-moved-${triage.id}'),
            // What shows it reads itself again.
            onPressed: () => triageMoved(context, ref, triage),
            icon: const Icon(Icons.trending_up, size: 18),
            label: const Text('To się ruszyło'),
          ),
          if (triage.canLetGo)
            TextButton.icon(
              key: Key('triage-let-go-${triage.id}'),
              onPressed: () => letTriageGo(context, ref, triage),
              icon: const Icon(Icons.air, size: 18),
              label: const Text('Odpuszczam'),
            ),
          TextButton.icon(
            key: Key('triage-postpone-${triage.id}'),
            onPressed: () async {
              if (await postponeTriage(context, ref, triage)) onChanged?.call();
            },
            icon: const Icon(Icons.update, size: 18),
            label: const Text('Przełóż'),
          ),
        ],
      ),
    );
  }
}
