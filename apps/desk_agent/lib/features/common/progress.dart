import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/progress_port.dart';

import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:desk_agent/features/common/mentionable.dart';

/// Where the sentence is asked for, in every place of the app.
const whatMoved = 'Co się ruszyło?';

/// The green of what moved, readable as text on a card in both themes.
Color movedColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF7BD88F)
    : const Color(0xFF1B7F3B);

/// The mark of a commitment or a matter that moved lately: PA's words beside
/// a green sign, under whatever the row says of its term.
class MovedLine extends StatelessWidget {
  const MovedLine(this.moved, {super.key});

  final Moved moved;

  @override
  Widget build(BuildContext context) {
    final color = movedColor(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(Icons.trending_up, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              moved.line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// The field "Co się ruszyło?" of a commitment and a matter: one sentence,
/// kept with Enter or ⌘↩. The words stay in the field when they could not be
/// kept.
class ProgressField extends StatefulWidget {
  const ProgressField({
    super.key,
    required this.onSay,
    this.focusNode,
    this.initial = '',
    this.onTyped,
    this.lines = 1,
    this.maxLength = progressMaxLength,
  });

  /// Its height in lines; above one it grows with the text and ⇧Enter makes a
  /// new line (Z16).
  final int lines;
  final int maxLength;

  /// Typed before and not sent yet.
  final String initial;

  /// Told of every change of the text.
  final ValueChanged<String>? onTyped;

  final FocusNode? focusNode;

  /// Keeps the sentence; false when it could not, and the field has it back.
  final Future<bool> Function(String text) onSay;

  @override
  State<ProgressField> createState() => _ProgressFieldState();
}

class _ProgressFieldState extends State<ProgressField> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initial)
    ..addListener(() => widget.onTyped?.call(_text.text));
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _say() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    // Emptied at once: what is typed while PA answers is the next sentence.
    _text.clear();
    final typed = widget.onTyped;
    final kept = await widget.onSay(text);
    if (!mounted) {
      if (!kept) typed?.call(text);
      return;
    }
    setState(() => _busy = false);
    if (!kept) {
      final next = _text.text.trim();
      _text.text = next.isEmpty ? text : '$text $next';
    }
  }

  /// Enter keeps the sentence in a field of several lines too (the owner's
  /// "shift+enter robił nową linię a enter zapisywał"); ⇧Enter, and an Enter
  /// that ends a composed character, go on to the field.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final enter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    final keys = HardwareKeyboard.instance;
    if (!enter ||
        event is KeyUpEvent ||
        keys.isShiftPressed ||
        keys.isMetaPressed ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        (_text.value.composing.isValid && !_text.value.composing.isCollapsed)) {
      return KeyEventResult.ignored;
    }
    // Held down, it saves once and adds no empty lines.
    if (event is KeyDownEvent) _say();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final many = widget.lines > 1;
    final field = _field(context, many);
    if (!many) return field;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: field,
    );
  }

  Widget _field(BuildContext context, bool many) {
    return SubmitScope(
      onSubmit: _busy ? null : _say,
      child: Mentionable(
        controller: _text,
        child: TextField(
        key: const Key('progress-text'),
        controller: _text,
        focusNode: widget.focusNode,
        maxLength: widget.maxLength,
        minLines: widget.lines,
        maxLines: many ? 10 : 1,
        keyboardType: many ? TextInputType.multiline : null,
        textAlignVertical: many ? null : TextAlignVertical.center,
        textCapitalization: TextCapitalization.sentences,
        // Enter keeps the sentence and the cursor stays for the next one.
        onEditingComplete: many ? null : () {},
        onSubmitted: many ? null : (_) => _say(),
        decoration: InputDecoration(
          hintText: whatMoved,
          counterText: '',
          isDense: true,
          prefixIcon: Icon(Icons.trending_up, color: movedColor(context)),
          suffixIcon: IconButton(
            key: const Key('progress-save'),
            tooltip: many ? 'Zapisz (Enter); nowa linia: ⇧Enter' : 'Zapisz',
            icon: const Icon(Icons.check),
            onPressed: _busy ? null : _say,
          ),
        ),
      ),),
    );
  }
}

/// Asks "Co się ruszyło?" about [title] in a dialog and keeps the sentence
/// with [onSave], which gives what went wrong, null when nothing did; then the
/// sentence stays in the dialog. True when it was kept.
Future<bool> askWhatMoved(
  BuildContext context,
  String title, {
  required Future<String?> Function(String text) onSave,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _WhatMovedDialog(title: title, onSave: onSave),
    ) ??
    false;

class _WhatMovedDialog extends StatefulWidget {
  const _WhatMovedDialog({required this.title, required this.onSave});

  final String title;
  final Future<String?> Function(String text) onSave;

  @override
  State<_WhatMovedDialog> createState() => _WhatMovedDialogState();
}

class _WhatMovedDialogState extends State<_WhatMovedDialog> {
  final _text = TextEditingController();
  bool _busy = false;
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

  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    final error = await widget.onSave(text);
    if (!mounted) return;
    if (error == null) {
      // Never the page under a dialog already closing.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop(true);
      }
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Not left while PA answers: the answer decides what is said and read.
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text(whatMoved),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title),
              const SizedBox(height: 12),
              Mentionable(
                controller: _text,
                child: TextField(
                key: const Key('what-moved-text'),
                controller: _text,
                autofocus: true,
                maxLength: progressMaxLength,
                textCapitalization: TextCapitalization.sentences,
                // The cursor stays, for a sentence that could not be kept.
                onEditingComplete: () {},
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(
                  hintText: 'Co już zrobiono, jednym zdaniem',
                  counterText: '',
                  errorText: _error,
                  errorMaxLines: 3,
                ),
              ),),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            key: const Key('what-moved-save'),
            onPressed: _busy || _text.text.trim().isEmpty ? null : _save,
            child: const Text('Zapisz'),
          ),
        ],
      ),
    );
  }
}

/// Keeps [text] on the commitment [routineId] and offers Cofnij. On a triage's own commitment the sentence answers
/// the triage, which has no undo.
Future<bool> sayOnCommitment(
  BuildContext context,
  WidgetRef ref,
  String routineId,
  String text,
) {
  final port = ref.read(deskProgressPortProvider);
  return _say(context, () async {
    final entry = await port.sayOnCommitment(routineId, text);
    return entry == null
        ? null
        : () => port.undoOnCommitment(routineId, entry.id);
  });
}

/// Keeps [text] as a note of the matter [matterId] and offers Cofnij.
Future<bool> sayOnMatter(
  BuildContext context,
  WidgetRef ref,
  String matterId,
  String text,
) {
  final port = ref.read(deskProgressPortProvider);
  return _say(context, () async {
    final id = await port.sayOnMatter(matterId, text);
    return () => port.undoOnMatter(matterId, id);
  });
}

/// Runs [write], which gives its undo or null for none, and says how it went.
Future<bool> _say(
  BuildContext context,
  Future<Future<void> Function()?> Function() write,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  // The page may be gone when the undo comes back.
  final container = ProviderScope.containerOf(context, listen: false);
  final Future<void> Function()? undo;
  try {
    undo = await write();
  } on ProgressException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    return false;
  }
  container.read(progressChangesProvider.notifier).state++;
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          undo == null ? 'Zapisane, triaż zamknięty' : 'Zapisane: ruszyło się',
        ),
        persist: false,
        // As long as the phone gives; ⌘Z works while it stands.
        duration: Duration(seconds: undo == null ? 4 : 10),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Cofnij',
                onPressed: () => undoProgress(messenger, container, undo!),
              ),
      ),
    );
  return true;
}

/// Takes a sentence back; a failure is a snackbar.
Future<void> undoProgress(
  ScaffoldMessengerState? messenger,
  ProviderContainer container,
  Future<void> Function() undo,
) async {
  try {
    await undo();
  } on ProgressException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Nie cofnięto: $e')));
  }
  container.read(progressChangesProvider.notifier).state++;
}

/// Sentences typed on a commitment and not sent, by its id: going on to
/// another task and back does not lose them (Z10 D2).
final _unsentProvider = Provider<Map<String, String>>((_) => {});

/// "Co się ruszyło?" of the commitment [routineId]; nothing on an older
/// personal-agent.
class CommitmentProgressField extends ConsumerWidget {
  const CommitmentProgressField({
    super.key,
    required this.routineId,
    this.focusNode,
  });

  /// The field's, for the page's ⌘L.
  final FocusNode? focusNode;

  final String routineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(commitmentProgressProvider(routineId)).valueOrNull == null) {
      return const SizedBox.shrink();
    }
    final unsent = ref.read(_unsentProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ProgressField(
        focusNode: focusNode,
        initial: unsent[routineId] ?? '',
        onTyped: (text) => text.isEmpty
            ? unsent.remove(routineId)
            : unsent[routineId] = text,
        onSay: (text) => sayOnCommitment(context, ref, routineId, text),
      ),
    );
  }
}

/// What moved on the commitment [routineId], the newest first.
class CommitmentProgressEntries extends ConsumerWidget {
  const CommitmentProgressEntries({super.key, required this.routineId});

  final String routineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries =
        ref.watch(commitmentProgressProvider(routineId)).valueOrNull ??
        const [];
    final port = ref.read(deskProgressPortProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in entries.take(30))
          ListTile(
            key: Key('progress-${e.id}'),
            dense: true,
            leading: Icon(
              e.isFile ? Icons.description_outlined : Icons.trending_up,
              color: movedColor(context),
            ),
            title: Text(e.text),
            subtitle: e.createdAt == null ? null : Text(_when(e.createdAt!)),
            trailing: IconButton(
              key: Key('progress-remove-${e.id}'),
              tooltip: 'Usuń',
              icon: const Icon(Icons.close),
              onPressed: () => undoProgress(
                ScaffoldMessenger.maybeOf(context),
                ProviderScope.containerOf(context, listen: false),
                () => port.undoOnCommitment(routineId, e.id),
              ),
            ),
          ),
      ],
    );
  }

  static String _when(DateTime at) {
    final d = at.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }
}
