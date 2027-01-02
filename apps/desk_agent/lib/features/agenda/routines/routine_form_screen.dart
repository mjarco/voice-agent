import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/features/routines/domain/routine_form_state.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/features/common/routines/routine_draft.dart';
import 'package:desk_agent/features/common/routines/routine_fields.dart';
import 'package:desk_agent/features/common/routines/routine_form_controller.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/common/nature.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/diet/meal_dialogs.dart';
import 'package:desk_agent/core/nature/nature_providers.dart';
import 'package:desk_agent/features/common/mentionable.dart';

/// The form of a new routine or task (A10): every field of the phone's and
/// the web's form — name; description; recurring / once / some day; the
/// schedule or the day and its window; the hour; the last day; what happens
/// to a missed day; the steps. One that exists is edited on its own page
/// (Z8 D2). Pops with the saved routine.
class RoutineFormScreen extends ConsumerStatefulWidget {
  const RoutineFormScreen({super.key});

  @override
  ConsumerState<RoutineFormScreen> createState() => _RoutineFormScreenState();
}

class _RoutineFormScreenState extends ConsumerState<RoutineFormScreen> {
  final _draft = RoutineDraft()
    ..steps.add(StepField())
    ..begin();

  /// The kind, importance and answers of a new one, said before it exists; an
  /// existing one is corrected on its page.
  Nature _nature = const Nature();

  /// Every answer typed, by key: another kind and back keeps them.
  final Map<String, String> _answers = {};
  String? _validation;

  DateTime get _today {
    final now = ref.read(routinesClockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  RoutineFormController get _controller =>
      ref.read(routineFormControllerProvider(null).notifier);

  late final StateController<Map<Object, String>> _unsaved = ref.read(
    unsavedEditsProvider.notifier,
  );
  bool _marked = false;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    // As on the page of one that exists: a switch of sections or ⌘W does not
    // drop what was written.
    final dirty = _draft.dirty;
    if (dirty == _marked) return;
    _marked = dirty;
    Future.microtask(
      () => markUnsaved(_unsaved, this, dirty ? 'nowe zadanie' : null),
    );
  }

  @override
  void dispose() {
    if (_marked) Future.microtask(() => markUnsaved(_unsaved, this, null));
    _draft.dispose();
    super.dispose();
  }

  /// A change takes the mark off the field the save refused.
  void _changed() => setState(() {
    _draft.invalid = null;
    _controller.clearErrorField();
  });

  /// One more step, with the cursor in it.
  void _addStep() {
    final step = StepField();
    setState(() => _draft.steps.add(step));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _draft.steps.contains(step)) step.focus.requestFocus();
    });
  }

  /// Enter in the step [i] (Z7 D2): on to the next one; in the last one a
  /// new one, unless it is still empty.
  void _nextStep(int i) {
    if (i + 1 < _draft.steps.length) {
      _draft.steps[i + 1].focus.requestFocus();
    } else if (_draft.steps[i].text.text.trim().isNotEmpty) {
      _addStep();
    }
  }

  Future<void> _pickRecipe(StepField step) async {
    final meal = await pickOwnMeal(context, title: 'Przepis do kroku');
    if (meal == null || !mounted) return;
    setState(() {
      step.recipeId = meal.id;
      step.recipeName = meal.name;
    });
  }

  /// Back with something written asks first.
  Future<void> _askToLeave() async {
    final drop = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('routine-unsaved'),
        title: const Text('Niezapisane zmiany'),
        content: const Text('Odrzucić nowe zadanie?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Wróć'),
          ),
          FilledButton(
            key: const Key('routine-unsaved-discard'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Odrzuć'),
          ),
        ],
      ),
    );
    if (drop == true && mounted) Navigator.of(context).pop();
  }

  Future<void> _save() async {
    final (input, problem) = _draft.input(_today);
    setState(() => _validation = problem);
    if (input == null) return;
    final saved = await saveAskingForOwedDay(
      context,
      _controller,
      () => _controller.save(input),
    );
    if (saved != null && mounted) _leave(saved);
  }

  /// Closes the form and keeps what was said of a new one behind it: the
  /// commitment itself is saved by then, so a failure is only told.
  void _leave(Routine saved) {
    final n = _nature;
    final navigator = Navigator.of(context);
    final answers = {
      for (final f in n.fields)
        if (f.value.isNotEmpty) f.key: f.value,
    };
    if (n.kind.isNotEmpty || n.importance.isNotEmpty) {
      unawaited(
        sayNature(
          ProviderScope.containerOf(context, listen: false),
          ScaffoldMessenger.maybeOf(context),
          NatureSubject.commitment,
          saved.id,
          kind: n.kind.isEmpty ? null : n.kind,
          importance: n.importance.isEmpty ? null : n.importance,
          details: answers.isEmpty ? null : answers,
        ),
      );
    }
    // An older personal-agent drops it unsaid.
    if (saved.description == null && _draft.description.text.isNotEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Zapisano bez opisu: ten personal-agent jeszcze go nie przechowuje.',
          ),
        ),
      );
    }
    navigator.pop(saved);
  }

  Nature _with({String? kind, String? importance, List<NatureField>? fields}) =>
      Nature(
        kind: kind ?? _nature.kind,
        kindBy: 'owner',
        importance: importance ?? _nature.importance,
        importanceBy: 'owner',
        fields: fields ?? _nature.fields,
      );

  Widget _natureOfNew(NatureWords words) => NatureEditor(
    inForm: true,
    buttons: true,
    words: words,
    nature: _nature,
    onKind: (v) => setState(
      () => _nature = _with(
        kind: v,
        fields: [
          for (final f in words.kind(v)?.fields ?? const <NatureField>[])
            NatureField(
              key: f.key,
              label: f.label,
              value: _answers[f.key] ?? '',
            ),
        ],
      ),
    ),
    onImportance: (v) => setState(() => _nature = _with(importance: v)),
    onAnswer: (key, text) async {
      _answers[key] = text;
      setState(
        () => _nature = _with(
          fields: [
            for (final f in _nature.fields)
              f.key == key
                  ? NatureField(key: key, label: f.label, value: text)
                  : f,
          ],
        ),
      );
      return true;
    },
  );

  // ⌘↩ and ⌘S save, as "Zapisz" does, when it is enabled (A29, Z8 D3).
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(routineFormControllerProvider(null));
    final save = state.saving || state.saved != null ? null : _save;
    return PopScope(
      canPop: !_draft.dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _askToLeave();
      },
      child: ShortcutScope(
        onSave: save,
        child: SubmitScope(
          onSubmit: save,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Nowa rutyna lub zadanie'),
              actions: [
                TextButton(
                  key: const Key('routine-cancel'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Anuluj'),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FilledButton(
                    key: const Key('routine-save'),
                    onPressed: save,
                    child: state.saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Zapisz (⌘S)'),
                  ),
                ),
              ],
            ),
            body: _form(context, state),
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context, RoutineFormState state) {
    final theme = Theme.of(context);
    final marked = _draft.invalid ?? state.errorField;
    final problem = _validation ?? state.error;
    // Each part keeps its fields as the window narrows and the two columns
    // become one.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Above the scrolled part, so a refusal is always seen.
        if (problem != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              problem,
              key: const Key('routine-problem'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        Expanded(
          child: SignalColumns(
            leftFlex: 3,
            rightFlex: 2,
            left: [
              Card(
                key: _whatKey,
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: _what(theme, marked),
                ),
              ),
            ],
            right: [
              SectionCard(
                key: _whenKey,
                icon: Icons.schedule,
                title: 'Kiedy',
                children: [
                  const SizedBox(height: 8),
                  RoutineTermFields(
                    draft: _draft,
                    today: _today,
                    marked: marked,
                    onChanged: _changed,
                    days: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  final _whatKey = GlobalKey();
  final _whenKey = GlobalKey();

  Widget _what(ThemeData theme, RoutineFormField? marked) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RoutineNameField(
        draft: _draft,
        autofocus: true,
        marked: marked == RoutineFormField.name,
        onChanged: _changed,
      ),
      const SizedBox(height: 12),
      RoutineDescriptionField(draft: _draft, onChanged: _changed),
      if (ref.watch(natureWordsProvider).valueOrNull case final words?) ...[
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('Rodzaj', style: theme.textTheme.titleSmall),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'gdy pominiesz, PA zgadnie, także ważność',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _natureOfNew(words),
      ],
      const SizedBox(height: 20),
      Text('Kroki', style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      for (var i = 0; i < _draft.steps.length; i++)
        Padding(
          // The field stays with its step when one above it goes.
          key: ObjectKey(_draft.steps[i]),
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Mentionable(
                  controller: _draft.steps[i].text,
                  child: TextField(
                    key: Key('routine-step-$i'),
                    controller: _draft.steps[i].text,
                    focusNode: _draft.steps[i].focus,
                    // Enter keeps the cursor for [_nextStep].
                    onEditingComplete: () {},
                    onSubmitted: (_) => _nextStep(i),
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      hintText: 'Krok ${i + 1}',
                      helperText: _draft.steps[i].recipeLine,
                    ),
                    // The recipe a text names goes when the text does.
                    onChanged: _draft.steps[i].named == null
                        ? null
                        : (_) => setState(() {}),
                  ),
                ),
              ),
              if (_draft.steps[i].recipeId == null)
                IconButton(
                  key: Key('routine-step-recipe-$i'),
                  tooltip: 'Połącz z przepisem',
                  icon: const Icon(Icons.menu_book_outlined),
                  onPressed: () => _pickRecipe(_draft.steps[i]),
                )
              else
                IconButton(
                  key: Key('routine-step-unlink-$i'),
                  tooltip: 'Odłącz przepis',
                  icon: const Icon(Icons.link_off),
                  onPressed: () => setState(_draft.steps[i].unlink),
                ),
              IconButton(
                tooltip: 'Usuń krok',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => setState(() {
                  _draft.steps.removeAt(i).dispose();
                  if (_draft.steps.isEmpty) _draft.steps.add(StepField());
                }),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('routine-add-step'),
          onPressed: _addStep,
          icon: const Icon(Icons.add),
          label: const Text('Dodaj krok'),
        ),
      ),
    ],
  );
}
