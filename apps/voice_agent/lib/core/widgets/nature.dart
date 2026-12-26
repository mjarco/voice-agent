import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/nature_words_provider.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/theme/app_colors.dart';

// What kind of thing a commitment or a matter is, and how much it matters
// (P4): a mark on every row that opens the choice, and the choice in full on
// the page. PA's guess carries a question mark; the owner's word does not.

/// The colour of a passed date: red for a deadline somebody demands, orange
/// for another and for a server without kinds, none for an idea.
Color? lateColor(BuildContext context, Lateness late) => switch (late) {
  Lateness.none => null,
  Lateness.orange || Lateness.plain => AppColors.of(context).warning,
  Lateness.red => Theme.of(context).colorScheme.error,
};

/// Keeps the owner's word and says how it went; what PA then knows, or null.
/// Takes the container and the messenger, not the page: an answer left by
/// leaving the page still goes out. [tell] says a refusal instead of the
/// messenger, whose words a sheet would cover.
Future<Nature?> sayNature(
  ProviderContainer container,
  ScaffoldMessengerState? messenger,
  NatureSubject subject,
  String id, {
  String? kind,
  String? importance,
  Map<String, String>? details,
  void Function(String why)? tell,
}) async {
  try {
    final kept = await container
        .read(naturePortProvider)
        .say(
          subject,
          id,
          kind: kind,
          importance: importance,
          details: details,
        );
    // Every list that shows it reads itself again.
    container.read(progressChangesProvider.notifier).state++;
    container.read(agendaChangesProvider.notifier).state++;
    return kept;
  } on NatureException catch (e) {
    final why = 'Nie zapisano: $e';
    tell == null
        ? messenger?.showSnackBar(SnackBar(content: Text(why)))
        : tell(why);
    return null;
  }
}

/// The mark on a row: the kind, and "Ważne" when it is. A tap opens the
/// choice. Nothing while PA knows neither.
class NatureMark extends ConsumerWidget {
  const NatureMark({
    super.key,
    required this.subject,
    required this.id,
    required this.title,
    required this.nature,
  });

  final NatureSubject subject;
  final String id;

  /// Names the thing in the sheet.
  final String title;
  final Nature? nature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = nature;
    if (n == null) return const SizedBox.shrink();
    final words = ref.watch(natureWordsProvider).valueOrNull;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final guessed = n.kindGuessed;
    final label = [
      if (n.kind.isNotEmpty) guessed ? '${n.kindLabel} ?' : n.kindLabel,
      if (n.isHigh)
        n.importanceGuessed ? '${n.importanceLabel} ?' : n.importanceLabel,
    ].join(' · ');
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: Semantics(
        button: words != null,
        child: InkWell(
          key: Key('nature-$id'),
          borderRadius: BorderRadius.circular(12),
          onTap: words == null
              ? null
              : () => showModalBottomSheet<void>(
                  context: context,
                  // Over the floating tab bar, which would cover the sheet.
                  useRootNavigator: true,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _NatureSheet(
                    subject: subject,
                    id: id,
                    title: title,
                    words: words,
                    nature: n,
                  ),
                ),
          // Taller than it looks, for the thumb.
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: guessed ? null : scheme.secondaryContainer,
                border: Border.all(
                  color: guessed
                      ? scheme.outlineVariant
                      : scheme.secondaryContainer,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (n.isHigh) ...[
                    Icon(Icons.priority_high, size: 12, color: scheme.error),
                    const SizedBox(width: 2),
                  ],
                  Flexible(
                    child: Text(
                      label.isEmpty ? n.importanceLabel : label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: guessed
                            ? scheme.onSurfaceVariant
                            : scheme.onSecondaryContainer,
                        fontStyle: guessed ? FontStyle.italic : null,
                      ),
                    ),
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

class _NatureSheet extends StatelessWidget {
  const _NatureSheet({
    required this.subject,
    required this.id,
    required this.title,
    required this.words,
    required this.nature,
  });

  final NatureSubject subject;
  final String id;
  final String title;
  final NatureWords words;
  final Nature nature;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          _SavedNature(
            subject: subject,
            id: id,
            words: words,
            nature: nature,
            inSheet: true,
          ),
        ],
      ),
    ),
  );
}

/// The choice on a commitment's or a matter's page, each word saved at once.
/// Nothing on an older personal-agent.
class NatureSection extends ConsumerWidget {
  const NatureSection({
    super.key,
    required this.subject,
    required this.id,
    required this.nature,
  });

  final NatureSubject subject;
  final String id;
  final Nature? nature;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words = ref.watch(natureWordsProvider).valueOrNull;
    if (words == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: _SavedNature(
        subject: subject,
        id: id,
        words: words,
        nature: nature,
      ),
    );
  }
}

/// [NatureEditor] over what PA has: shows its answer to each word at once.
class _SavedNature extends StatefulWidget {
  const _SavedNature({
    required this.subject,
    required this.id,
    required this.words,
    required this.nature,
    this.inSheet = false,
  });

  final NatureSubject subject;
  final String id;
  final NatureWords words;
  final Nature? nature;

  /// In a sheet a refusal is said above the choice.
  final bool inSheet;

  @override
  State<_SavedNature> createState() => _SavedNatureState();
}

class _SavedNatureState extends State<_SavedNature> {
  late Nature? _nature = widget.nature;
  String? _refused;

  @override
  void didUpdateWidget(_SavedNature old) {
    super.didUpdateWidget(old);
    if (!identical(old.nature, widget.nature)) _nature = widget.nature;
  }

  @override
  Widget build(BuildContext context) {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    Future<bool> say({
      String? kind,
      String? importance,
      Map<String, String>? details,
    }) async {
      final kept = await sayNature(
        container,
        messenger,
        widget.subject,
        widget.id,
        kind: kind,
        importance: importance,
        details: details,
        tell: widget.inSheet && mounted
            ? (why) => mounted
                  ? setState(() => _refused = why)
                  : messenger?.showSnackBar(SnackBar(content: Text(why)))
            : null,
      );
      if (kept != null && mounted) {
        setState(() {
          _nature = kept;
          _refused = null;
        });
      }
      return kept != null;
    }

    final editor = NatureEditor(
      words: widget.words,
      nature: _nature,
      onKind: (v) => unawaited(say(kind: v)),
      onImportance: (v) => unawaited(say(importance: v)),
      onAnswer: (key, text) => say(details: {key: text}),
    );
    final refused = _refused;
    if (refused == null) return editor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          refused,
          key: const Key('nature-refused'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        const SizedBox(height: 8),
        editor,
      ],
    );
  }
}

/// The kinds, the importance, and the answers the chosen kind asks for.
class NatureEditor extends StatelessWidget {
  const NatureEditor({
    super.key,
    required this.words,
    required this.nature,
    required this.onKind,
    required this.onImportance,
    required this.onAnswer,
    this.inForm = false,
  });

  final NatureWords words;
  final Nature? nature;
  final ValueChanged<String> onKind;
  final ValueChanged<String> onImportance;
  /// True when it was kept; else the same words go out again later.
  final Future<bool> Function(String key, String text) onAnswer;

  /// In a form each letter is told: its save may come with the cursor still
  /// in the field.
  final bool inForm;

  @override
  Widget build(BuildContext context) {
    final n = nature ?? const Nature();
    final theme = Theme.of(context);
    Widget choice(
      String value,
      String label,
      bool chosen,
      bool guessed,
      ValueChanged<String> onChosen,
    ) => ChoiceChip(
      key: Key('nature-choice-$value'),
      label: Text(chosen && guessed ? '$label ?' : label),
      selected: chosen && !guessed,
      side: chosen && guessed
          ? BorderSide(color: theme.colorScheme.primary)
          : null,
      onSelected: (_) => onChosen(value),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final k in words.kinds)
              choice(k.kind, k.label, n.kind == k.kind, n.kindGuessed, onKind),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in words.importances)
              choice(
                value,
                label,
                n.importance == value,
                n.importanceGuessed,
                onImportance,
              ),
          ],
        ),
        if (n.kindGuessed || n.importanceGuessed)
          Text(
            'PA zgaduje to ze znakiem „?”. Dotknij, żeby potwierdzić.',
            style: theme.textTheme.bodySmall,
          ),
        if (n.needsDate)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Nie ma daty: na kiedy to musi być?',
              key: const Key('nature-needs-date'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.of(context).warning,
              ),
            ),
          ),
        for (final f in n.fields)
          Padding(
            // Another kind asks other questions: its own fields.
            key: ValueKey('nature-field-${n.kind}-${f.key}'),
            padding: const EdgeInsets.only(top: 12),
            child: _Answer(
              field: f,
              eager: inForm,
              onSay: (text) => onAnswer(f.key, text),
            ),
          ),
      ],
    );
  }
}

/// One answer, kept with the keyboard's Done, when the cursor leaves it, or
/// with the page.
class _Answer extends StatefulWidget {
  const _Answer({
    required this.field,
    required this.onSay,
    required this.eager,
  });

  final NatureField field;
  final Future<bool> Function(String text) onSay;
  final bool eager;

  @override
  State<_Answer> createState() => _AnswerState();
}

class _AnswerState extends State<_Answer> {
  late final _text = TextEditingController(text: widget.field.value);
  late final _focus = FocusNode()..addListener(_left);
  late String _said = widget.field.value;

  @override
  void didUpdateWidget(_Answer old) {
    super.didUpdateWidget(old);
    final value = widget.field.value;
    if (value == old.field.value) return;
    // Read again from PA; what is being typed stays, its cursor too.
    final typed = _text.text.trim();
    if (typed != value && typed == _said) _text.text = value;
    _said = value;
  }

  @override
  void dispose() {
    _say();
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _left() {
    if (!_focus.hasFocus) _say();
  }

  void _say() {
    unawaited(_send());
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text == _said) return;
    final before = _said;
    _said = text;
    final kept = await widget.onSay(text);
    if (!kept && mounted && _said == text) _said = before;
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: Key('nature-answer-${widget.field.key}'),
    controller: _text,
    focusNode: _focus,
    maxLength: natureAnswerMaxLength,
    textCapitalization: TextCapitalization.sentences,
    onChanged: widget.eager ? (_) => _say() : null,
    onSubmitted: (_) => _say(),
    decoration: InputDecoration(
      labelText: widget.field.label,
      isDense: true,
      counterText: '',
      border: const OutlineInputBorder(),
    ),
  );
}
