import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/models/routine.dart';

import 'package:desk_agent/features/matters/matter_tree.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/core/shortcuts/picker_search.dart';
import 'package:desk_agent/core/text_limit.dart';
import 'package:desk_agent/features/common/mentionable.dart';
import 'package:pa_core/core/models/field_limits.dart';
import 'package:flutter/services.dart';

// The dialogs of the matters section (A11): the phone's
// (apps/voice_agent's matter_dialogs.dart and matter_form_screen.dart) as
// desktop dialogs, and the picker of what to join to a matter, which no
// client had.

/// The owner's answer to a proposed matter: accept it as active, accept it as
/// already closed, or drop it. Shown on the list and on the matter's page.
class ProposedActions extends StatelessWidget {
  const ProposedActions({
    super.key,
    required this.idSuffix,
    required this.onAccept,
    required this.onDrop,
  });

  /// Makes the buttons' keys unique on a list of several proposals.
  final String idSuffix;
  final void Function(MatterStatus status) onAccept;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        FilledButton(
          key: Key('matter-accept-$idSuffix'),
          onPressed: () => onAccept(MatterStatus.active),
          child: const Text('Przyjmij'),
        ),
        OutlinedButton(
          key: Key('matter-accept-closed-$idSuffix'),
          onPressed: () => onAccept(MatterStatus.closed),
          child: const Text('Przyjmij jako zamkniętą'),
        ),
        TextButton(
          key: Key('matter-drop-$idSuffix'),
          onPressed: onDrop,
          child: const Text('Odrzuć'),
        ),
      ],
    );
  }
}

/// "Nie udało się [what]: [message]", the message being the server's own.
void showMatterError(BuildContext context, String what, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Nie udało się $what: $message')));
}

Future<bool?> confirmDrop(BuildContext context) => confirmMatterAction(
  context,
  key: const Key('matter-drop-dialog'),
  title: 'Odrzucić sprawę?',
  content: 'Proponowana sprawa zostanie usunięta.',
  action: 'Odrzuć',
);

/// A yes/no dialog; its confirm button has the key `matter-confirm`.
Future<bool?> confirmMatterAction(
  BuildContext context, {
  Key? key,
  required String title,
  required String content,
  required String action,
}) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: key,
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(
          key: const Key('matter-cancel'),
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Anuluj'),
        ),
        TextButton(
          key: const Key('matter-confirm'),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
}

/// Asks for a line of text, starting from [initial]. Null when cancelled;
/// an empty string when the owner cleared the field.
Future<String?> askMatterText(
  BuildContext context, {
  required String title,
  String initial = '',
  bool multiline = false,
  String? hint,
  int? maxLength,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _TextDialog(
      title: title,
      initial: initial,
      multiline: multiline,
      hint: hint ?? title,
      maxLength: maxLength,
    ),
  );
}

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.initial,
    required this.multiline,
    required this.hint,
    this.maxLength,
  });

  final String title;
  final String initial;
  final bool multiline;
  final String hint;
  final int? maxLength;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        child: Mentionable(
          controller: _controller,
          child: TextField(
          key: const Key('matter-text-field'),
          controller: _controller,
          autofocus: true,
          minLines: widget.multiline ? 3 : 1,
          maxLines: widget.multiline ? 16 : 1,
          maxLength: widget.maxLength,
          maxLengthEnforcement: MaxLengthEnforcement.none,
          inputFormatters: [
            if (widget.maxLength case final max?) RuneLimit(max),
          ],
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: widget.hint),
          onSubmitted: widget.multiline ? null : (_) => _save(),
        ),),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('matter-text-save'),
          onPressed: _save,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}

/// A new matter as the form gives it.
typedef NewMatter = ({String title, String keywords, String nextStep});

/// Asks for a new matter: a title, optional keywords and a next step, the
/// fields of the phone's and the web's form.
/// The form of a new matter; with [parentTitle], a mini matter inside that
/// one (A27).
Future<NewMatter?> askNewMatter(BuildContext context, {String? parentTitle}) {
  return showDialog<NewMatter>(
    context: context,
    builder: (_) => _NewMatterDialog(parentTitle: parentTitle),
  );
}

class _NewMatterDialog extends StatefulWidget {
  const _NewMatterDialog({this.parentTitle});

  final String? parentTitle;

  @override
  State<_NewMatterDialog> createState() => _NewMatterDialogState();
}

class _NewMatterDialogState extends State<_NewMatterDialog> {
  final _title = TextEditingController();
  final _keywords = TextEditingController();
  final _nextStep = TextEditingController();
  bool _titleMissing = false;

  @override
  void dispose() {
    _title.dispose();
    _keywords.dispose();
    _nextStep.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _titleMissing = true);
      return;
    }
    Navigator.pop<NewMatter>(context, (
      title: title,
      keywords: _keywords.text.trim(),
      nextStep: _nextStep.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('matter-new-dialog'),
      title: Text(
        widget.parentTitle == null
            ? 'Nowa sprawa'
            : 'Nowa mini sprawa w: ${widget.parentTitle}',
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Mentionable(
              controller: _title,
              child: TextField(
              key: const Key('matter-form-title'),
              controller: _title,
              maxLength: PaLimits.matterTitle,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: [RuneLimit(PaLimits.matterTitle)],
              buildCounter: nearLimitCounter,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Tytuł',
                errorText: _titleMissing ? 'Sprawa potrzebuje tytułu' : null,
              ),
              onChanged: (_) {
                if (_titleMissing) setState(() => _titleMissing = false);
              },
            ),),
            const SizedBox(height: 12),
            TextField(
              key: const Key('matter-form-keywords'),
              controller: _keywords,
              maxLength: PaLimits.matterKeywords,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: [RuneLimit(PaLimits.matterKeywords)],
              buildCounter: nearLimitCounter,
              decoration: const InputDecoration(
                labelText: 'Słowa kluczowe',
                helperText: 'Po nich agent rozpozna sprawę w rozmowie',
              ),
            ),
            const SizedBox(height: 12),
            Mentionable(
              controller: _nextStep,
              child: TextField(
              key: const Key('matter-form-next-step'),
              controller: _nextStep,
              maxLength: PaLimits.matterText,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: [RuneLimit(PaLimits.matterText)],
              buildCounter: nearLimitCounter,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Następny krok'),
              onSubmitted: (_) => _save(),
            ),),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('matter-form-save'),
          onPressed: _save,
          // "Utwórz", not "Otwórz": the button makes the matter (the
          // owner's "nie ma guzika stwórz tylko otwórz").
          child: const Text('Utwórz'),
        ),
      ],
    );
  }
}

/// Asks for the fields of [m] in one window (E, Z7 D1): the title, the next
/// step, what it waits for and the keywords. [save] gets the changed ones;
/// refused, the window stays with what was typed and says why. True when
/// something was saved.
Future<bool> editMatterFields(
  BuildContext context,
  MatterSummary m,
  Future<void> Function(MatterEdit edit) save,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _MatterEditDialog(matter: m, save: save),
    ) ??
    false;

/// The changed fields of a matter; null for one left as it was.
typedef MatterEdit = ({
  String? title,
  String? nextStep,
  String? waitingFor,
  String? keywords,
});

class _MatterEditDialog extends StatefulWidget {
  const _MatterEditDialog({required this.matter, required this.save});

  final MatterSummary matter;
  final Future<void> Function(MatterEdit edit) save;

  @override
  State<_MatterEditDialog> createState() => _MatterEditDialogState();
}

class _MatterEditDialogState extends State<_MatterEditDialog> {
  late final _title = TextEditingController(text: widget.matter.title);
  late final _nextStep = TextEditingController(text: widget.matter.nextStep);
  late final _waitingFor = TextEditingController(
    text: widget.matter.waitingFor,
  );
  late final _keywords = TextEditingController(text: widget.matter.keywords);
  bool _titleMissing = false;
  bool _saving = false;
  String? _refused;

  @override
  void dispose() {
    _title.dispose();
    _nextStep.dispose();
    _waitingFor.dispose();
    _keywords.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_title.text.trim().isEmpty) {
      setState(() => _titleMissing = true);
      return;
    }
    String? changed(TextEditingController c, String was) {
      final now = c.text.trim();
      return now == was.trim() ? null : now;
    }

    final m = widget.matter;
    final edit = (
      title: changed(_title, m.title),
      nextStep: changed(_nextStep, m.nextStep),
      waitingFor: changed(_waitingFor, m.waitingFor),
      keywords: changed(_keywords, m.keywords),
    );
    final same = edit == (
      title: null,
      nextStep: null,
      waitingFor: null,
      keywords: null,
    );
    if (same) return Navigator.pop(context, false);
    setState(() {
      _saving = true;
      _refused = null;
    });
    try {
      await widget.save(edit);
      if (mounted) Navigator.pop(context, true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _refused = 'Nie udało się zapisać: ${matterErrorText(e)}';
      });
    }
  }

  Widget _field(
    String key,
    TextEditingController controller,
    String label,
    int max, {
    bool first = false,
  }) => Padding(
    padding: EdgeInsets.only(top: first ? 0 : 12),
    child: Mentionable(
      controller: controller,
      child: TextField(
      key: Key('matter-edit-form-$key'),
      controller: controller,
      autofocus: first,
      maxLength: max,
      maxLengthEnforcement: MaxLengthEnforcement.none,
      inputFormatters: [RuneLimit(max)],
      buildCounter: nearLimitCounter,
      decoration: InputDecoration(
        labelText: label,
        errorText: first && _titleMissing ? 'Sprawa potrzebuje tytułu' : null,
      ),
      onChanged: first && _titleMissing
          ? (_) => setState(() => _titleMissing = false)
          : null,
      onSubmitted: (_) => _save(),
    ),),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    // Until PA answers: a refusal has to find the window here.
    canPop: !_saving,
    child: AlertDialog(
    key: const Key('matter-edit-dialog'),
    title: const Text('Edytuj sprawę'),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _field('title', _title, 'Tytuł', PaLimits.matterTitle, first: true),
            _field(
              'next-step',
              _nextStep,
              'Następny krok',
              PaLimits.matterText,
            ),
            _field('waiting-for', _waitingFor, 'Czeka na', PaLimits.matterText),
            _field(
              'keywords',
              _keywords,
              'Słowa kluczowe',
              PaLimits.matterKeywords,
            ),
            if (_refused case final why?)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  why,
                  key: const Key('matter-edit-form-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Anuluj'),
      ),
      FilledButton(
        key: const Key('matter-edit-form-save'),
        onPressed: _saving ? null : _save,
        child: const Text('Zapisz'),
      ),
    ],
    ),
  );
}

/// A new task of a matter: its name and its day, `YYYY-MM-DD`, or null for
/// someday.
typedef NewMatterTask = ({String name, String? dueOn});

/// Asks for a task to add to a matter's agenda: the name and when (someday,
/// today, tomorrow, or a day picked).
Future<NewMatterTask?> askMatterTask(BuildContext context, DateTime today) {
  return showDialog<NewMatterTask>(
    context: context,
    builder: (_) =>
        _TaskDialog(today: DateTime(today.year, today.month, today.day)),
  );
}

class _TaskDialog extends StatefulWidget {
  const _TaskDialog({required this.today});
  final DateTime today;

  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  late final _controller = TextEditingController();
  DateTime? _day;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pick() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? widget.today,
      firstDate: widget.today,
      lastDate: widget.today.add(const Duration(days: 730)),
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  void _save() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop<NewMatterTask>(context, (
      name: name,
      dueOn: _day == null ? null : _iso(_day!),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final tomorrow = widget.today.add(const Duration(days: 1));
    final picked = _day != null && _day != widget.today && _day != tomorrow;
    return AlertDialog(
      title: const Text('Dodaj zadanie'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Mentionable(
              controller: _controller,
              child: TextField(
              key: const Key('matter-task-name'),
              controller: _controller,
              maxLength: PaLimits.commitmentName,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: [RuneLimit(PaLimits.commitmentName)],
              buildCounter: nearLimitCounter,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Co trzeba zrobić'),
              onSubmitted: (_) => _save(),
            ),),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('matter-task-someday'),
                  label: const Text('Kiedyś'),
                  selected: _day == null,
                  onSelected: (_) => setState(() => _day = null),
                ),
                ChoiceChip(
                  key: const Key('matter-task-today'),
                  label: const Text('Dziś'),
                  selected: _day == widget.today,
                  onSelected: (_) => setState(() => _day = widget.today),
                ),
                ChoiceChip(
                  key: const Key('matter-task-tomorrow'),
                  label: const Text('Jutro'),
                  selected: _day == tomorrow,
                  onSelected: (_) => setState(() => _day = tomorrow),
                ),
                ChoiceChip(
                  key: const Key('matter-task-pick'),
                  label: Text(
                    picked ? '${_day!.day}.${_day!.month}' : 'Dzień…',
                  ),
                  selected: picked,
                  onSelected: (_) => _pick(),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('matter-task-save'),
          onPressed: _save,
          child: const Text('Dodaj'),
        ),
      ],
    );
  }
}

/// What the owner picked to join to a matter.
typedef LinkTarget = ({MatterLinkKind kind, String targetId});

/// The picker of a routine (or task) or a pin to join to the matter
/// [matterId] (A11 D2). What is joined to this matter already is left out; a
/// routine joined to another matter is shown, but cannot be picked (PA joins
/// a thing to one matter at most).
Future<LinkTarget?> pickLinkTarget(
  BuildContext context, {
  required String matterId,
  required Set<String> joined,
}) {
  return showDialog<LinkTarget>(
    context: context,
    builder: (_) => _LinkPicker(matterId: matterId, joined: joined),
  );
}

class _LinkPicker extends ConsumerStatefulWidget {
  const _LinkPicker({required this.matterId, required this.joined});

  final String matterId;
  final Set<String> joined;

  @override
  ConsumerState<_LinkPicker> createState() => _LinkPickerState();
}

class _LinkPickerState extends ConsumerState<_LinkPicker> {
  MatterLinkKind _kind = MatterLinkKind.routine;
  String _query = '';

  bool _matches(String name) =>
      _query.isEmpty || name.toLowerCase().contains(_query.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final candidates = ref.watch(linkCandidatesProvider);
    return AlertDialog(
      key: const Key('matter-link-dialog'),
      title: const Text('Dołącz do sprawy'),
      content: SizedBox(
        width: 520,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<MatterLinkKind>(
              segments: const [
                ButtonSegment(
                  value: MatterLinkKind.routine,
                  label: Text('Zadania i rutyny'),
                  icon: Icon(Icons.event_repeat_outlined),
                ),
                ButtonSegment(
                  value: MatterLinkKind.pin,
                  label: Text('Pinezki'),
                  icon: Icon(Icons.push_pin_outlined),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 12),
            // ↓ to the results, then Enter picks one (A29).
            PickerSearch(
              child: TextField(
                key: const Key('matter-link-search'),
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Szukaj po nazwie',
                ),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: candidates.when(
                // Keeps what it shows while it reads again (a change notice, ⌘R).
                skipLoadingOnReload: true,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) =>
                    Center(child: Text('Nie udało się wczytać: $e')),
                data: (c) => _kind == MatterLinkKind.routine
                    ? _routines(c.routines)
                    : _pins(c.pins),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
      ],
    );
  }

  Widget _routines(List<Routine> all) {
    final shown = [
      for (final r in all)
        if (!widget.joined.contains(r.id) && _matches(r.name)) r,
    ];
    if (shown.isEmpty) return const _Nothing();
    return ListView(
      children: [
        for (final r in shown)
          _row(
            key: 'matter-link-pick-${r.id}',
            icon: r.isRecurring ? Icons.event_repeat_outlined : Icons.task_alt,
            name: r.name,
            elsewhere: r.matterId != null && r.matterId != widget.matterId
                ? r.matterTitle ?? 'innej'
                : null,
            paused: r.status == RoutineStatus.paused,
            target: (kind: MatterLinkKind.routine, targetId: r.id),
          ),
      ],
    );
  }

  Widget _pins(List<PinSummary> all) {
    final shown = [
      for (final p in all)
        if (!widget.joined.contains(p.recordId) && _matches(p.pinName)) p,
    ];
    if (shown.isEmpty) return const _Nothing();
    return ListView(
      children: [
        for (final p in shown)
          _row(
            key: 'matter-link-pick-${p.recordId}',
            icon: Icons.push_pin_outlined,
            name: p.pinName,
            target: (kind: MatterLinkKind.pin, targetId: p.recordId),
          ),
      ],
    );
  }

  Widget _row({
    required String key,
    required IconData icon,
    required String name,
    required LinkTarget target,
    String? elsewhere,
    bool paused = false,
  }) {
    final notes = [
      if (paused) 'wstrzymana',
      if (elsewhere != null) 'w sprawie: $elsewhere',
    ];
    return ListTile(
      key: Key(key),
      dense: true,
      enabled: elsewhere == null,
      leading: Icon(icon),
      title: Text(name),
      subtitle: notes.isEmpty ? null : Text(notes.join(' · ')),
      onTap: () => Navigator.pop<LinkTarget>(context, target),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) =>
      const Center(child: Text('Nic do dołączenia.'));
}

/// Where a matter is moved (A27): under the matter [parentId], or to the top
/// when it is null.
typedef MoveTarget = ({String? parentId, String label});

/// "Przenieś do sprawy…" (A27; personal-agent's `POST /matters/{id}/move`):
/// the matters [matter] can go under, each with its path, and "Na najwyższy
/// poziom" when it is a mini matter now. Left out: the matter itself and
/// every matter below it (a cycle), its present parent, proposed matters,
/// and closed ones while it is open (PA puts no open matter under a closed
/// one).
Future<MoveTarget?> pickMoveTarget(
  BuildContext context, {
  required MatterSummary matter,
}) {
  return showDialog<MoveTarget>(
    context: context,
    builder: (_) => _MovePicker(matter: matter),
  );
}

/// The matters [matter] may be moved under, from the list [all].
List<MatterSummary> moveCandidates(
  MatterSummary matter,
  List<MatterSummary> all,
) {
  final below = <String>{matter.id};
  void collect(MatterTreeNode n, bool inside) {
    final here = inside || n.id == matter.id;
    if (here) below.add(n.id);
    for (final c in n.children) {
      collect(c, here);
    }
  }

  for (final root in buildMatterTree(all)) {
    collect(root, false);
  }
  final open = matter.status != MatterStatus.closed;
  return [
    for (final m in all)
      if (!below.contains(m.id) &&
          m.id != matter.parentId &&
          m.status != MatterStatus.proposed &&
          !(open && m.status == MatterStatus.closed))
        m,
  ];
}

class _MovePicker extends ConsumerStatefulWidget {
  const _MovePicker({required this.matter});

  final MatterSummary matter;

  @override
  ConsumerState<_MovePicker> createState() => _MovePickerState();
}

class _MovePickerState extends ConsumerState<_MovePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final lists = ref.watch(mattersProvider);
    final m = widget.matter;
    return AlertDialog(
      key: const Key('matter-move-dialog'),
      title: Text('Przenieś „${m.title}” do sprawy'),
      content: SizedBox(
        width: 520,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ↓ to the results, then Enter picks one (A29).
            PickerSearch(
              child: TextField(
                key: const Key('matter-move-search'),
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Szukaj po nazwie',
                ),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ),
            const SizedBox(height: 8),
            if (m.parentId != null)
              ListTile(
                key: const Key('matter-move-top'),
                dense: true,
                leading: const Icon(Icons.vertical_align_top),
                title: const Text('Na najwyższy poziom'),
                subtitle: const Text('Przestanie być mini sprawą'),
                onTap: () => Navigator.pop<MoveTarget>(context, (
                  parentId: null,
                  label: 'najwyższy poziom',
                )),
              ),
            Expanded(
              child: lists.when(
                // Keeps what it shows while it reads again (a change notice, ⌘R).
                skipLoadingOnReload: true,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) =>
                    Center(child: Text('Nie udało się wczytać: $e')),
                data: (l) => _list(moveCandidates(m, l.matters)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
      ],
    );
  }

  Widget _list(List<MatterSummary> all) {
    final q = _query.toLowerCase();
    final shown = [
      for (final c in all)
        if (q.isEmpty || pathLabel(c.titlePath).toLowerCase().contains(q)) c,
    ];
    if (shown.isEmpty) {
      return const Center(child: Text('Nie ma sprawy, pod którą by pasowała.'));
    }
    return ListView(
      children: [
        for (final c in shown)
          ListTile(
            key: Key('matter-move-pick-${c.id}'),
            dense: true,
            leading: Icon(
              c.isMini ? Icons.subdirectory_arrow_right : Icons.topic_outlined,
            ),
            title: Text(c.title),
            subtitle: c.path.isEmpty
                ? null
                : Text(pathLabel(c.path.map((p) => p.title))),
            trailing: MatterStatusBadge(status: c.status),
            onTap: () => Navigator.pop<MoveTarget>(context, (
              parentId: c.id,
              label: pathLabel(c.titlePath),
            )),
          ),
      ],
    );
  }
}
