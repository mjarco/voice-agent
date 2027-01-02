import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pin_draft_store.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/pin_writer_provider.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';
import 'package:desk_agent/features/common/mentionable.dart';

/// The form for a new pin and for an edit, the phone's `PinFormScreen` laid
/// out on the right of Pinezki (A14 D1).
///
/// New pin: PA proposes a title (and aliases) for the text as it is typed
/// (`POST /pins/suggest`, writes nothing), until the owner types a title. A
/// failed proposal blocks nothing. Edit: only the changed fields are sent.
/// A refused save keeps both fields and shows PA's own message.
///
/// What is typed stays in [pinDraftsProvider] until a save or Anuluj, so
/// opening another pin or another section loses nothing while the app runs.
class PinForm extends ConsumerStatefulWidget {
  const PinForm({super.key, this.pin});

  /// The pin to edit; null for a new pin.
  final PinDetail? pin;

  /// How long the text must stay unchanged before a title is proposed.
  static const proposalDelay = Duration(milliseconds: 800);

  @override
  ConsumerState<PinForm> createState() => _PinFormState();
}

class _PinFormState extends ConsumerState<PinForm> {
  late final TextEditingController _title;
  late final TextEditingController _text;

  Timer? _proposalTimer;

  /// Grows with every change of the text, so only the answer for the current
  /// text is taken.
  int _proposalRound = 0;
  bool _proposing = false;
  bool _proposalFailed = false;
  bool _titleTyped = false;
  bool _saving = false;
  bool _draftRestored = false;
  List<String> _aliases = const [];

  bool get _isEdit => widget.pin != null;
  String get _draftKey => widget.pin?.recordId ?? '';
  String get _startingText => widget.pin?.text ?? '';
  String get _startingTitle => widget.pin?.pinName ?? '';

  bool get _canSave =>
      !_saving && _text.text.trim().isNotEmpty && _title.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: _startingTitle);
    _text = TextEditingController(text: _startingText);
    final draft = ref.read(pinDraftsProvider)[_draftKey];
    if (draft != null) {
      _draftRestored = true;
      _title.text = draft.title;
      _text.text = draft.text;
      _titleTyped = draft.titleTyped;
      _aliases = draft.aliases;
      if (!_titleTyped) _proposeNow();
    }
  }

  @override
  void dispose() {
    _proposalTimer?.cancel();
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  void _keepDraft() {
    final title = _title.text;
    final text = _text.text;
    final pin = widget.pin;
    final titleLeft = title.trim().isNotEmpty && (pin != null || _titleTyped);
    final nothingToKeep = text.trim().isEmpty && !titleLeft;
    final unchanged =
        pin != null && title.trim() == pin.pinName && text == pin.text;
    if (nothingToKeep || unchanged) {
      _dropDraft();
      return;
    }
    final drafts = ref.read(pinDraftsProvider.notifier);
    drafts.state = {
      ...drafts.state,
      _draftKey: PinDraft(
        title: title,
        text: text,
        titleTyped: _titleTyped,
        aliases: _aliases,
      ),
    };
  }

  void _dropDraft() {
    final drafts = ref.read(pinDraftsProvider.notifier);
    if (!drafts.state.containsKey(_draftKey)) return;
    drafts.state = {...drafts.state}..remove(_draftKey);
  }

  void _discardDraft() {
    _dropDraft();
    _proposalTimer?.cancel();
    _proposalRound++;
    setState(() {
      _draftRestored = false;
      _title.text = _startingTitle;
      _text.text = _startingText;
      _titleTyped = false;
      _proposing = false;
      _proposalFailed = false;
      _aliases = const [];
    });
  }

  void _proposeNow() {
    if (_isEdit || _text.text.trim().isEmpty) return;
    _proposing = true;
    _propose(++_proposalRound, _text.text);
  }

  void _onTextChanged(String text) {
    _keepDraft();
    if (_isEdit) {
      setState(() {});
      return;
    }
    _proposalTimer?.cancel();
    final round = ++_proposalRound;
    _aliases = const [];
    if (text.trim().isEmpty) {
      setState(() => _proposing = false);
      return;
    }
    setState(() => _proposing = true);
    _proposalTimer = Timer(PinForm.proposalDelay, () => _propose(round, text));
  }

  Future<void> _propose(int round, String text) async {
    try {
      final proposal = await ref
          .read(deskPinWriterProvider)
          .suggestPinFromText(text);
      if (!mounted || round != _proposalRound) return;
      setState(() {
        _proposing = false;
        _proposalFailed = false;
        _aliases = proposal.aliases;
        if (!_titleTyped) _title.text = proposal.name;
      });
      _keepDraft();
    } catch (_) {
      if (!mounted || round != _proposalRound) return;
      setState(() {
        _proposing = false;
        _proposalFailed = true;
        _aliases = const [];
      });
    }
  }

  void _cancel() {
    _dropDraft();
    final pin = widget.pin;
    ref.read(pinPaneProvider.notifier).state = pin == null
        ? const PinPaneEmpty()
        : PinPaneView(pin.recordId);
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final text = _text.text;
    final name = _title.text.trim();
    final pin = widget.pin;
    final pane = ref.read(pinPaneProvider.notifier);

    final changedName = pin != null && name != pin.pinName ? name : null;
    final changedText = pin != null && text != pin.text ? text : null;
    if (pin != null && changedName == null && changedText == null) {
      _dropDraft();
      pane.state = PinPaneView(pin.recordId);
      return;
    }

    _proposalTimer?.cancel();
    _proposalRound++;
    setState(() {
      _saving = true;
      _proposing = false;
    });
    final writer = ref.read(deskPinWriterProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = pin == null
          ? await writer.createTextPin(
              PinTextCreateRequest(text: text, name: name, aliases: _aliases),
            )
          : await writer.editPin(
              pin.recordId,
              name: changedName,
              text: changedText,
            );
      if (!mounted) return;
      _dropDraft();
      ref.invalidate(pinsProvider);
      ref.invalidate(pinDetailProvider(saved.pin.recordId));
      pane.state = PinPaneView(saved.pin.recordId);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              pin == null
                  ? 'Przypięto „${saved.pin.pinName}”'
                  : 'Zapisano „${saved.pin.pinName}”',
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final gone = e is PinNotFoundException;
      final reason = gone
          ? 'tej pinezki już nie ma'
          : e is PinsException
          ? e.message
          : '$e';
      if (gone) ref.invalidate(pinsProvider);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Nie zapisano: $reason'),
            action: gone
                ? SnackBarAction(
                    label: 'Kopiuj tekst',
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: text)),
                  )
                : null,
          ),
        );
    }
  }

  String? _titleHelper() {
    if (_proposing) return 'PA proponuje tytuł…';
    if (_proposalFailed && _title.text.trim().isEmpty) {
      return 'Brak propozycji, wpisz tytuł';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SubmitScope(
      // ⌘↩ saves too, beside ⌘S (A29).
      onSubmit: _canSave ? _save : null,
      child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEdit ? 'Edycja pinezki' : 'Nowa pinezka',
              style: theme.textTheme.titleLarge,
            ),
            if (_draftRestored)
              Row(
                key: const Key('pin-form-draft'),
                children: [
                  Expanded(
                    child: Text(
                      'Przywrócono niezapisany szkic.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('pin-form-draft-discard'),
                    onPressed: _saving ? null : _discardDraft,
                    child: const Text('Odrzuć'),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Mentionable(
              controller: _title,
              draft: true,
              child: TextField(
              key: const Key('pin-form-title'),
              controller: _title,
              enabled: !_saving,
              decoration: InputDecoration(
                labelText: 'Tytuł',
                helperText: _titleHelper(),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) {
                setState(() => _titleTyped = value.isNotEmpty);
                _keepDraft();
              },
            ),),
            const SizedBox(height: 12),
            Expanded(
              child: Mentionable(
                controller: _text,
                draft: true,
                child: TextField(
                key: const Key('pin-form-text'),
                controller: _text,
                enabled: !_saving,
                autofocus: !_isEdit && _text.text.isEmpty,
                expands: true,
                maxLines: null,
                minLines: null,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText:
                      'Tekst (markdown; „- [ ] …” to punkt do odhaczenia)',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: _onTextChanged,
              ),),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('pin-form-cancel'),
                  onPressed: _saving ? null : _cancel,
                  child: const Text('Anuluj'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('pin-form-save'),
                  onPressed: _canSave ? _save : null,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Zapisz'),
                ),
              ],
            ),
          ],
        ),
      ),
    ));
  }
}
