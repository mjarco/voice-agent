import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/before_quit.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/features/journal/journal_text.dart';

/// The time now, which a test sets.
final journalClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// The Mondays of the weeks whose text could not be saved, for the page to
/// name when another week is shown.
final journalUnsavedProvider = StateProvider<Set<DateTime>>((ref) {
  ref.watch(deskConfigProvider.select((c) => c.apiBaseUrl));
  return const {};
});

/// The week from a Monday, open for writing. It lives as long as the app, not
/// as its page: a section or a tab left with text not saved yet goes on
/// saving, and two tabs show one text. Another address is another journal.
final journalWeekProvider =
    ChangeNotifierProvider.family<JournalWeek, DateTime>((ref, monday) {
      final address = ref.watch(
        deskConfigProvider.select((c) => c.apiBaseUrl ?? ''),
      );
      final quit = ref.read(beforeQuitProvider);
      final week = JournalWeek(
        monday,
        draftKey: '${_draftsOf(address)}${_dayKey(monday)}',
        // Read when used: a new token must not drop the text.
        repo: () => ref.read(filesRepositoryProvider),
        prefs: SharedPreferences.getInstance,
        clock: ref.read(journalClockProvider),
        onUnsaved: (unsaved) {
          final all = ref.read(journalUnsavedProvider);
          if (all.contains(monday) == unsaved) return;
          ref.read(journalUnsavedProvider.notifier).state = unsaved
              ? {...all, monday}
              : ({...all}..remove(monday));
        },
      );
      quit.add(week.beforeQuit);
      ref.onDispose(() => quit.remove(week.beforeQuit));
      return week;
    });

String _draftsOf(String address) => 'journal_draft:$address|';
String _dayKey(DateTime d) => d.toIso8601String().substring(0, 10);

/// The weeks with a text kept on this Mac and not saved yet, at [address]:
/// the page opens them, so that they save (written offline on Sunday, the
/// app started on Monday).
Future<List<DateTime>> journalDrafts(String address) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final start = _draftsOf(address);
    return [
      for (final k in prefs.getKeys())
        if (k.startsWith(start)) ?DateTime.tryParse(k.substring(start.length)),
    ];
  } on Object {
    return const [];
  }
}

/// One week's file and its text (Z6.1). It saves by itself once nothing was
/// typed or moved for [saveAfter] (Z14; the owner's "np. 7s bez interakcji"),
/// and at once when the page or the window is left. Until the save lands, the text is also kept in this Mac's
/// preferences, so quitting or a lost network loses nothing: the next opening
/// brings it back and saves it. A file changed elsewhere meanwhile is never
/// overwritten: [conflict] asks what to do.
class JournalWeek extends ChangeNotifier {
  JournalWeek(
    this.monday, {
    required this.draftKey,
    required FilesRepository Function() repo,
    required Future<SharedPreferences> Function() prefs,
    required DateTime Function() clock,
    void Function(bool unsaved)? onUnsaved,
  }) : _repo = repo,
       _prefs = prefs,
       _clock = clock,
       _onUnsaved = onUnsaved {
    controller.addListener(_edited);
  }

  static const saveAfter = Duration(seconds: 7);

  /// Writing without a pause is saved this often all the same.
  static const saveAtLeast = Duration(minutes: 2);
  static const draftEvery = Duration(milliseconds: 200);
  static const retryAfter = Duration(seconds: 15);

  /// A request with no answer by then counts as no network: PA's client has
  /// no limit of its own for files.
  static const answerWithin = Duration(seconds: 30);

  final DateTime monday;
  final String draftKey;
  final FilesRepository Function() _repo;
  final Future<SharedPreferences> Function() _prefs;
  final DateTime Function() _clock;
  final void Function(bool unsaved)? _onUnsaved;
  final TextEditingController controller = TextEditingController();

  String get path => journalPath(monday);

  /// What the file holds and its version; null while there is no file.
  String _file = '';
  String? _etag;

  /// The text that needs no saving: as read, or as last saved, with the day's
  /// empty heading added.
  String _clean = '';
  String _seen = '';
  TextSelection? _seenAt;

  /// Texts sent whose answer never came: the file holding one of them was
  /// written from here, not elsewhere.
  List<String> _sent = [];

  /// The day last gone to, whose heading a file read anew gets again.
  DateTime? _day;

  /// Changes whenever a file read replaces the text: the editor starts a new
  /// history then, so that ⌘Z cannot bring back a text older than the file.
  int version = 0;

  bool loaded = false;
  Object? loadError;
  bool saving = false;
  Object? saveError;

  /// The file was written elsewhere since it was read here.
  bool conflict = false;

  /// The answer to [conflict] is being carried out: no typing meanwhile.
  bool resolving = false;

  /// When the last key was typed here.
  DateTime? editedAt;

  Timer? _saveTimer;
  Timer? _latestTimer;
  Timer? _draftTimer;
  Future<void>? _loading;
  bool _gone = false;

  bool get dirty => controller.text != _clean;

  /// Whether the file is there: a week with no entry has none.
  bool get hasFile => _etag != null;

  void _tell() {
    if (_gone) return;
    _onUnsaved?.call(dirty && (conflict || saveError != null));
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(keepDraft());
    _gone = true;
    _saveTimer?.cancel();
    _latestTimer?.cancel();
    _draftTimer?.cancel();
    controller.dispose();
    super.dispose();
  }

  /// Reads the file, or reads it again when nothing waits to be saved.
  Future<void> open() => _loading ??= _read().whenComplete(() {
    _loading = null;
  });

  Future<({String text, String? etag})> _fetch({String? ifNoneMatch}) async {
    try {
      final c = await _repo()
          .read(path, ifNoneMatch: ifNoneMatch)
          .timeout(answerWithin, onTimeout: _noAnswer);
      return (text: utf8.decode(c.bytes), etag: c.etag);
    } on FileNotFoundException {
      return (text: '', etag: null);
    } on FormatException {
      // Saving it would lose the bytes that do not decode.
      throw const FilesException('plik nie jest tekstem UTF-8');
    }
  }

  static Never _noAnswer() =>
      throw const FilesUnavailableException('brak odpowiedzi');

  Future<void> _read() async {
    if (loaded && (dirty || saving)) return;
    final was = _etag;
    try {
      final f = await _fetch(ifNoneMatch: loaded ? was : null);
      final draft = loaded ? null : await _draft();
      // Written here, or saved, while the answer was on its way.
      if (_gone || (loaded && (dirty || saving || _etag != was))) return;
      loadError = null;
      conflict = false;
      if (draft != null && journalFileText(draft.text, monday) != f.text) {
        _sent = draft.sent;
        _file = _clean = f.text;
        // Its own version, unless the file is what was sent from here.
        _etag = _sent.contains(f.text) ? f.etag : draft.etag;
        _show(draft.text);
        _saveSoon();
      } else if (!loaded || f.text != _file || f.etag != was) {
        // A draft equal to the file was saved, only not forgotten yet.
        if (draft != null) await _dropDraft();
        if (_gone) return;
        final day = _day;
        final follow =
            day != null &&
            controller.selection.baseOffset ==
                endOfDay(controller.text, monday, day);
        _file = f.text;
        _etag = f.etag;
        _clean = day == null ? f.text : withDay(f.text, monday, day);
        if (_clean != controller.text) {
          version++;
          _show(_clean);
          if (follow) _caretTo(endOfDay(_clean, monday, day));
        }
      }
      loaded = true;
    } on FileNotModified {
      loadError = null;
    } catch (e) {
      loadError = e;
    }
    _tell();
  }

  /// Shows [text], the caret at the same words.
  void _show(String text) {
    final old = controller.text;
    final caret = controller.selection.baseOffset.clamp(0, old.length);
    final shorter = math.min(old.length, text.length);
    var same = 0;
    while (same < shorter && old[same] == text[same]) {
      same++;
    }
    final at = caret <= same
        ? caret
        : (text.length - (old.length - caret)).clamp(same, text.length);
    _seen = text;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at),
    );
  }

  void _caretTo(int at) =>
      controller.selection = TextSelection.collapsed(offset: at);

  /// Adds the heading of [day] when it has none and, with [moveCaret], puts
  /// the caret under it. The heading alone is not written to the file.
  void goTo(DateTime day, {bool moveCaret = true}) {
    if (!loaded || resolving) return;
    _day = day;
    final wasDirty = dirty;
    final text = withDay(controller.text, monday, day);
    if (text != controller.text) {
      if (!wasDirty) _clean = text;
      _show(text);
    }
    if (moveCaret) _caretTo(endOfDay(text, monday, day));
    _tell();
  }

  void _edited() {
    final at = controller.selection;
    final moved = at != _seenAt;
    _seenAt = at;
    if (controller.text == _seen) {
      // Only the caret moved: the owner is still at it.
      if (moved && (_saveTimer?.isActive ?? false) && saveError == null) {
        _saveSoon();
      }
      return;
    }
    _seen = controller.text;
    editedAt = _clock();
    if (!dirty && !saving) {
      // Back to what the file holds: nothing to save, nothing to keep.
      _saveTimer?.cancel();
      _latestTimer?.cancel();
      _latestTimer = null;
      saveError = null;
      unawaited(_dropDraft());
      if (conflict) {
        conflict = false;
        unawaited(open());
      }
    } else {
      _draftTimer ??= Timer(draftEvery, keepDraft);
      if (!conflict) _saveSoon();
    }
    _tell();
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(saveAfter, save);
    _latestTimer ??= Timer(saveAtLeast, save);
  }

  /// The save going on, if one is.
  Future<void>? _running;

  /// Saves now what is not saved yet (⌘S, and by itself after a pause), what
  /// was written during a save going on too.
  Future<void> save() async {
    _saveTimer?.cancel();
    _latestTimer?.cancel();
    _latestTimer = null;
    while (_running != null) {
      await _running;
      // It is tried again by itself.
      if (saveError != null) return;
    }
    if (_gone || !loaded || conflict || resolving || !dirty) return;
    await (_running = _save().whenComplete(() => _running = null));
  }

  Future<void> _save() async {
    final text = controller.text;
    final out = journalFileText(text, monday);
    if (out == _file || (out.isEmpty && _etag == null)) {
      _clean = text;
      saveError = null;
      await _dropDraft();
      _tell();
      return;
    }
    saving = true;
    _tell();
    // The last few are enough: the file can hold only one of them.
    _sent = [out, ..._sent.where((t) => t != out).take(4)];
    await keepDraft();
    try {
      final w = await _write(
        utf8.encode(out),
      ).timeout(answerWithin, onTimeout: _noAnswer);
      _saved(text, out, w.etag);
    } on FilesException catch (e) {
      if (e is FileChangedException || e is FileExistsException) {
        await _changed(text, out);
      } else {
        saveError = e;
      }
    } catch (e) {
      saveError = e;
    } finally {
      saving = false;
    }
    if (_gone) return;
    if (!dirty) {
      await _dropDraft();
    } else {
      // Written on during the save: the draft now stands on the new version.
      await keepDraft();
      if (!conflict && saveError == null) _saveSoon();
      // Tried again by itself while the network is away.
      if (saveError is FilesUnavailableException) {
        _saveTimer?.cancel();
        _saveTimer = Timer(retryAfter, save);
      }
    }
    _tell();
  }

  void _saved(String text, String out, String? etag) {
    _file = out;
    _etag = etag;
    if (!_gone) _clean = text;
    _sent = [];
    saveError = null;
  }

  /// The file is not the one read here: written elsewhere, or by a save of
  /// ours whose answer was lost.
  Future<void> _changed(String text, String out) async {
    try {
      final f = await _fetch();
      if (f.text == out) return _saved(text, out, f.etag);
      if (_sent.contains(f.text)) {
        _file = f.text;
        _etag = f.etag;
        saveError = null;
        return;
      }
      conflict = true;
      saveError = null;
    } catch (e) {
      saveError = e;
    }
  }

  Future<WrittenFile> _write(List<int> bytes) async {
    final repo = _repo();
    final etag = _etag;
    if (etag != null) {
      try {
        return await repo.replace(path, bytes, etag: etag);
      } on FileNotFoundException {
        // Deleted or renamed elsewhere: the text here is written anew.
        _etag = null;
      }
    }
    try {
      return await repo.create(path, bytes);
    } on FileNotFoundException {
      // The first entry of a year, or the first of all: PA makes a folder
      // whose parent exists.
      for (final dir in [journalFolder, parentTreePath(path)]) {
        try {
          await repo.makeDir(dir);
        } on FileExistsException {
          // There already.
        }
      }
      return repo.create(path, bytes);
    }
  }

  /// After a [conflict]: the file as it is now, with this text kept as a file
  /// beside it when [keepMine].
  Future<void> takeTheirs({required bool keepMine}) async {
    if (resolving) return;
    resolving = true;
    _tell();
    try {
      // Read first: without it this text must stay.
      await _fetch();
      if (keepMine) {
        final name = baseTreeName(path).replaceFirst('.md', ' (kopia).md');
        await writeUnique(
          _repo(),
          FolderTarget(parentTreePath(path)),
          name,
          utf8.encode(controller.text),
        ).timeout(answerWithin, onTimeout: _noAnswer);
      }
      await _dropDraft();
      _saveTimer?.cancel();
      saveError = null;
      _sent = [];
      _file = '';
      _etag = null;
      loaded = false;
      await _read();
    } catch (e) {
      saveError = e;
    } finally {
      resolving = false;
      _tell();
    }
  }

  Future<({String text, String? etag, List<String> sent})?> _draft() async {
    try {
      final raw = (await _prefs()).getString(draftKey);
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return (
        text: j['text'] as String,
        etag: j['etag'] as String?,
        sent: [...?(j['sent'] as List?)?.cast<String>()],
      );
    } on Object {
      return null;
    }
  }

  /// The text is kept here first: the save may not make it before the quit.
  Future<void> beforeQuit() async {
    await keepDraft();
    await save();
  }

  /// Keeps the text not saved yet on this Mac.
  Future<void> keepDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    if (_gone || !loaded || !dirty) return;
    final raw = jsonEncode({
      'text': controller.text,
      'etag': _etag,
      'sent': _sent,
    });
    try {
      await (await _prefs()).setString(draftKey, raw);
    } on Object {
      // No preferences: the save itself still runs.
    }
  }

  Future<void> _dropDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    try {
      await (await _prefs()).remove(draftKey);
    } on Object {
      // None was kept.
    }
  }
}
