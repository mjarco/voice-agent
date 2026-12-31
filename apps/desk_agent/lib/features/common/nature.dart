import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/network/nature_port.dart';

import 'package:desk_agent/core/nature/nature_providers.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/features/common/signals.dart';

// What kind of thing a commitment or a matter is, and how much it matters
// (P4): a mark on every row that changes in one move, and on the page the
// choice in full with the answers its kind asks for. PA's guess carries a
// question mark; the owner's word does not.

/// The colour of a passed date: red for a deadline somebody demands, orange
/// for another, none for an idea. A server without kinds keeps red.
Color? lateColor(BuildContext context, Lateness late) => switch (late) {
  Lateness.none => null,
  Lateness.orange =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFFFB95C)
        : const Color(0xFF9A5B00),
  // The dark scheme's own red is a pale pink, too near the orange.
  Lateness.red || Lateness.plain =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFFF6B5E)
        : Theme.of(context).colorScheme.error,
};

/// Keeps the owner's word and says how it went. True when it was kept.
///
/// Takes the container and the messenger, not the page: an answer left by
/// leaving the page still goes out.
Future<bool> sayNature(
  ProviderContainer container,
  ScaffoldMessengerState? messenger,
  NatureSubject subject,
  String id, {
  String? kind,
  String? importance,
  Map<String, String>? details,
}) async {
  try {
    await container
        .read(deskNaturePortProvider)
        .say(subject, id, kind: kind, importance: importance, details: details);
  } on NatureException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    return false;
  }
  // Every list that shows it reads itself again.
  container.read(progressChangesProvider.notifier).state++;
  return true;
}

/// The mark on a row: the kind, and "Ważne" when it is. A click, or Tab and
/// Enter, opens the choice of both. Nothing while PA knows neither.
class NatureMark extends ConsumerWidget {
  const NatureMark({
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
    final n = nature;
    if (n == null) return const SizedBox.shrink();
    final words = ref.watch(natureWordsProvider).valueOrNull;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final guessed = n.kindGuessed;
    final color = guessed ? scheme.outline : scheme.onSecondaryContainer;
    final label = [
      if (n.kind.isNotEmpty) guessed ? '${n.kindLabel} ?' : n.kindLabel,
      if (n.isHigh)
        n.importanceGuessed ? '${n.importanceLabel} ?' : n.importanceLabel,
    ].join(' · ');
    final mark = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: guessed ? null : scheme.secondaryContainer,
        border: Border.all(
          color: guessed ? scheme.outlineVariant : scheme.secondaryContainer,
        ),
        borderRadius: BorderRadius.circular(9),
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
                color: color,
                fontStyle: guessed ? FontStyle.italic : null,
              ),
            ),
          ),
        ],
      ),
    );
    if (words == null) return mark;
    PopupMenuItem<(String?, String?)> item(
      String key,
      String label,
      (String?, String?) value,
      bool said,
      bool guessed,
    ) => PopupMenuItem(
      key: Key('nature-$key-$id'),
      value: value,
      height: 36,
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: said
                ? const Icon(Icons.check, size: 18)
                : guessed
                ? const Icon(Icons.question_mark, size: 14)
                : null,
          ),
          Text(label),
        ],
      ),
    );
    return PopupMenuButton<(String?, String?)>(
      key: Key('nature-$id'),
      tooltip: guessed
          ? 'PA zgaduje: potwierdź albo popraw'
          : 'Rodzaj i ważność',
      padding: EdgeInsets.zero,
      onSelected: (v) => sayNature(
        ProviderScope.containerOf(context, listen: false),
        ScaffoldMessenger.maybeOf(context),
        subject,
        id,
        kind: v.$1,
        importance: v.$2,
      ),
      itemBuilder: (_) => [
        for (final k in words.kinds)
          item(
            k.kind,
            k.label,
            (k.kind, null),
            n.kind == k.kind && !n.kindGuessed,
            n.kind == k.kind,
          ),
        const PopupMenuDivider(),
        for (final (value, label) in words.importances)
          item(
            value,
            label,
            (null, value),
            n.importance == value && !n.importanceGuessed,
            n.importance == value,
          ),
      ],
      child: mark,
    );
  }
}

/// The choice in full: the kinds, the importance, and the answers the chosen
/// kind asks for. On a page each is saved at once; a form keeps them until
/// its save.
class NatureEditor extends StatelessWidget {
  const NatureEditor({
    super.key,
    required this.words,
    required this.nature,
    required this.onKind,
    required this.onImportance,
    required this.onAnswer,
    this.inForm = false,
    this.buttons = false,
  });

  /// Every choice on a button, a kind's with its icon and colour (Z13), in
  /// place of the two lines to open.
  final bool buttons;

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
    // One line each, as the owner asked (Z10): a guess has a "?" and is
    // confirmed by picking the same again.
    Widget select(
      String key,
      String label,
      List<(String, String)> choices,
      String chosen,
      bool guessed,
      ValueChanged<String> onChosen,
    ) {
      final shown = choices.where((c) => c.$1 == chosen).firstOrNull?.$2;
      return SizedBox(
        width: 200,
        child: MergeSemantics(
          child: Semantics(
            button: true,
            value: shown ?? 'nie wybrano',
            child: PopupMenuButton<String>(
              key: Key('nature-select-$key'),
              tooltip: guessed
                  ? 'PA zgaduje: wybierz, żeby potwierdzić'
                  : label,
              initialValue: chosen.isEmpty ? null : chosen,
              position: PopupMenuPosition.under,
              onSelected: onChosen,
              itemBuilder: (_) => [
                for (final (value, name) in choices)
                  CheckedPopupMenuItem(
                    key: Key('nature-choice-$value'),
                    value: value,
                    checked: value == chosen,
                    child: Text(value == chosen && guessed ? '$name ?' : name),
                  ),
              ],
              child: InputDecorator(
                isEmpty: shown == null,
                decoration: InputDecoration(
                  labelText: label,
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: const Icon(Icons.arrow_drop_down),
                  suffixIconConstraints: const BoxConstraints(minWidth: 32),
                ),
                child: Text(
                  shown == null ? '' : (guessed ? '$shown ?' : shown),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: guessed
                      ? TextStyle(
                          fontStyle: FontStyle.italic,
                          color: theme.colorScheme.onSurfaceVariant,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (buttons) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in words.kinds)
                ChoiceChip(
                  key: Key('nature-choice-${k.kind}'),
                  avatar: Icon(
                    kindIcon(k.kind),
                    size: 18,
                    color: kindColor(context, k.kind),
                  ),
                  showCheckmark: false,
                  label: Text(k.label),
                  selected: n.kind == k.kind,
                  onSelected: (_) => onKind(k.kind),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Ważność', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in words.importances)
                ChoiceChip(
                  key: Key('nature-choice-$value'),
                  label: Text(label),
                  selected: n.importance == value,
                  onSelected: (_) => onImportance(value),
                ),
            ],
          ),
        ] else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              select(
                'kind',
                'Rodzaj',
                [for (final k in words.kinds) (k.kind, k.label)],
                n.kind,
                n.kindGuessed,
                onKind,
              ),
              select(
                'importance',
                'Ważność',
                words.importances,
                n.importance,
                n.importanceGuessed,
                onImportance,
              ),
            ],
          ),
        if (n.needsDate)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Nie ma daty: na kiedy to musi być?',
              key: const Key('nature-needs-date'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: lateColor(context, Lateness.orange),
              ),
            ),
          ),
        for (final f in n.fields)
          Padding(
            // Another kind asks other questions: its own fields.
            key: ValueKey('nature-field-${n.kind}-${f.key}'),
            padding: const EdgeInsets.only(top: 8),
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

/// One answer, kept with Enter, when the cursor leaves it, or with the page.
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

/// The editor on a commitment's or a matter's page, each choice saved at
/// once. Nothing on an older personal-agent.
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
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: NatureEditor(
        words: words,
        nature: nature,
        onKind: (v) => sayNature(container, messenger, subject, id, kind: v),
        onImportance: (v) =>
            sayNature(container, messenger, subject, id, importance: v),
        onAnswer: (key, text) =>
            sayNature(container, messenger, subject, id, details: {key: text}),
      ),
    );
  }
}
