import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/theme/app_colors.dart';

/// Where the sentence is asked for, in every place of the app.
const whatMoved = 'Co się ruszyło?';

/// The mark of a commitment or a matter that moved lately: PA's words beside
/// a green sign, under whatever the row says of its term.
class MovedLine extends StatelessWidget {
  const MovedLine(this.moved, {super.key});

  final Moved moved;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).success;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(Icons.trending_up, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              moved.line,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps a sentence and gives its undo, null when there is none (the
/// sentence answered a triage).
typedef KeepSentence = Future<Future<void> Function()?> Function(String text);

/// The row "Co się ruszyło?" of a commitment and a matter: a tap opens the
/// sheet with the keyboard, its microphone opens it listening.
class ProgressField extends ConsumerWidget {
  const ProgressField({super.key, required this.title, required this.keep});

  /// What the sentence is about, shown in the sheet.
  final String title;
  final KeepSentence keep;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    void open({bool speak = false}) => unawaited(
      sayWhatMoved(context, ref, title: title, keep: keep, speak: speak),
    );
    // Its own node for a screen reader, apart from the history under it.
    return Semantics(
      container: true,
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('progress-field'),
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(
                  Icons.trending_up,
                  size: 20,
                  color: AppColors.of(context).success,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    whatMoved,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
                if (ref.watch(dictationButtonProvider) != null)
                  IconButton(
                    key: const Key('progress-speak'),
                    tooltip: 'Powiedz, co się ruszyło',
                    icon: const Icon(Icons.mic_none),
                    onPressed: () => open(speak: true),
                  ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// Asks "Co się ruszyło?" about [title], keeps the sentence with [keep] and
/// offers Cofnij. A sentence that could not be kept stays in the sheet, as a
/// spoken one is not said twice; with the sheet pulled down meanwhile the
/// message repeats it. With neither
/// [speak] nor [type] the sheet waits for the choice.
Future<void> sayWhatMoved(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required KeepSentence keep,
  bool speak = false,
  bool type = true,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  // The page may be gone when the undo comes back.
  final container = ProviderScope.containerOf(context, listen: false);
  void changed() {
    container.read(progressChangesProvider.notifier).state++;
    container.read(agendaChangesProvider.notifier).state++;
  }

  // Run by the write itself, not by the sheet's result: the sheet can be
  // pulled down before PA has answered.
  void kept(Future<void> Function()? undo) {
    changed();
    _tellKept(messenger, undo, changed);
  }

  await showModalBottomSheet<void>(
    context: context,
    // Over the floating tab bar, which would cover the sheet's button.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _WhatMovedSheet(
      title: title,
      keep: keep,
      speak: speak,
      type: type && !speak,
      onClosedTriage: changed,
      onKept: kept,
      onLost: (said, text) => messenger?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 10),
          content: Text('$said: „$text”'),
        ),
      ),
    ),
  );
}

void _tellKept(
  ScaffoldMessengerState? messenger,
  Future<void> Function()? undo,
  VoidCallback changed,
) {
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          undo == null ? 'Zapisane, triaż zamknięty' : 'Zapisane: ruszyło się',
        ),
        persist: false,
        duration: const Duration(seconds: 10),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Cofnij',
                onPressed: () async {
                  try {
                    await undo();
                  } on ProgressException catch (e) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('Nie cofnięto: ${e.message}')),
                    );
                  }
                  changed();
                },
              ),
      ),
    );
}

class _WhatMovedSheet extends ConsumerStatefulWidget {
  const _WhatMovedSheet({
    required this.title,
    required this.keep,
    required this.speak,
    required this.type,
    required this.onClosedTriage,
    required this.onKept,
    required this.onLost,
  });

  final String title;
  final KeepSentence keep;
  final bool speak;
  final bool type;

  /// The triage was closed elsewhere: the lists behind are stale.
  final VoidCallback onClosedTriage;
  final void Function(Future<void> Function()? undo) onKept;

  /// Not kept, and the sheet is gone.
  final void Function(String said, String text) onLost;

  @override
  ConsumerState<_WhatMovedSheet> createState() => _WhatMovedSheetState();
}

class _WhatMovedSheetState extends ConsumerState<_WhatMovedSheet> {
  final _text = TextEditingController();
  bool _busy = false;

  /// Words are on their way from the microphone.
  bool _listening = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Spoken words go after what is there, so a sentence can be said in two
  /// goes and corrected between them.
  void _heard(String said) {
    final before = _text.text.trimRight();
    final all = before.isEmpty ? said.trim() : '$before ${said.trim()}';
    _text.value = TextEditingValue(
      text: all,
      selection: TextSelection.collapsed(offset: all.length),
    );
  }

  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy || _listening) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final undo = await widget.keep(text);
      // Never the page under a sheet already closing.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
      widget.onKept(undo);
    } on Object catch (e) {
      final said = switch (e) {
        TriageException(closed: true) => 'Ten triaż jest już zamknięty',
        TriageException(unsupported: true) ||
        ProgressException(unsupported: true) =>
          'Ten personal-agent jest starszy i tego nie zna',
        TriageException(:final message) ||
        ProgressException(:final message) => 'Nie zapisano: $message',
        _ => 'Nie zapisano: PA nie odpowiada',
      };
      if (e case TriageException(closed: true)) widget.onClosedTriage();
      if (!mounted) {
        widget.onLost(said, text);
        return;
      }
      setState(() {
        _busy = false;
        _error = said;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dictation = ref.watch(dictationButtonProvider);
    return PopScope(
      canPop: !_busy,
      child: Padding(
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
            Text(whatMoved, style: theme.textTheme.titleLarge),
            Text(widget.title, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            TextField(
              key: const Key('what-moved-text'),
              controller: _text,
              autofocus: widget.type,
              minLines: 1,
              maxLines: 5,
              maxLength: progressMaxLength,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                hintText: 'Co już zrobiono, jednym zdaniem',
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: dictation?.call(
                      onText: _heard,
                      start: widget.speak,
                      onBusy: (b) => setState(() => _listening = b),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  key: const Key('what-moved-save'),
                  onPressed: _busy || _listening || _text.text.trim().isEmpty
                      ? null
                      : _save,
                  child: const Text('Zapisz'),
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

/// "Co się ruszyło" on a commitment's page: the field, and what was said and
/// saved before, each with its Usuń. Nothing on an older personal-agent.
class CommitmentProgress extends ConsumerWidget {
  const CommitmentProgress({
    super.key,
    required this.routineId,
    required this.title,
  });

  final String routineId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref
        .watch(commitmentProgressProvider(routineId))
        .valueOrNull;
    if (entries == null) return const SizedBox.shrink();
    final port = ref.read(progressPortProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProgressField(
          title: title,
          keep: (text) async {
            final e = await port.sayOnCommitment(routineId, text);
            return e == null
                ? null
                : () => port.undoOnCommitment(routineId, e.id);
          },
        ),
        for (final e in entries.take(30))
          Semantics(
            container: true,
            child: ListTile(
            key: Key('progress-${e.id}'),
            dense: true,
            leading: Icon(
              e.isFile ? Icons.description_outlined : Icons.trending_up,
              color: AppColors.of(context).success,
            ),
            title: Text(e.text),
            subtitle: e.createdAt == null ? null : Text(_when(e.createdAt!)),
            trailing: IconButton(
              key: Key('progress-remove-${e.id}'),
              tooltip: 'Usuń',
              icon: const Icon(Icons.close),
              onPressed: () => _remove(context, port, e.id),
            ),
          ),
          ),
      ],
    );
  }

  Future<void> _remove(
    BuildContext context,
    ProgressPort port,
    String id,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await port.undoOnCommitment(routineId, id);
    } on ProgressException catch (e) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Nie usunięto: ${e.message}')),
      );
    }
    container.read(progressChangesProvider.notifier).state++;
    container.read(agendaChangesProvider.notifier).state++;
  }

  static String _when(DateTime at) {
    final d = at.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }
}
