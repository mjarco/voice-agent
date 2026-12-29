import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/features/journal/journal_text.dart';

/// The time now, which a test sets.
final journalClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

/// The week from a Monday, open for writing. It lives as long as the app, not
/// as its page: a section or a tab left with text not saved yet goes on
/// saving, and two tabs show one text.
final journalWeekProvider =
    ChangeNotifierProvider.family<JournalWeek, DateTime>(
      (ref, monday) => JournalWeek(
        monday,
        // Read when used: a new address must not drop the text.
        repo: () => ref.read(filesRepositoryProvider),
        prefs: SharedPreferences.getInstance,
      ),
    );

/// One week's file and its text (Z6.1). It saves by itself a second after the
/// last key. Until the save lands, the text is also kept in this Mac's
/// preferences, so quitting or a lost network loses nothing: the next opening
/// brings it back and saves it. A file changed elsewhere meanwhile is never
/// overwritten: [conflict] asks what to do.
class JournalWeek extends ChangeNotifier {
  JournalWeek(
    this.monday, {
    required FilesRepository Function() repo,
    required Future<SharedPreferences> Function() prefs,
  }) : _repo = repo,
       _prefs = prefs {
    controller.addListener(_edited);
  }

  static const saveAfter = Duration(seconds: 1);
  static const _draftAfter = Duration(milliseconds: 200);

  final DateTime monday;
  final FilesRepository Function() _repo;
  final Future<SharedPreferences> Function() _prefs;
  final TextEditingController controller = TextEditingController();

  String get path => journalPath(monday);
  String get _draftKey => 'journal_draft:$path';

  /// What the file holds and its version; null while there is no file.
  String _file = '';
  String? _etag;

  /// The text that needs no saving: as read, or as last saved, with the day's
  /// empty heading added.
  String _clean = '';
  String _seen = '';

  bool loaded = false;
  Object? loadError;
  bool saving = false;
  Object? saveError;

  /// The file was written elsewhere since it was read here.
  bool conflict = false;

  Timer? _saveTimer;
  Timer? _draftTimer;
  Future<void>? _loading;
  bool _gone = false;

  bool get dirty => controller.text != _clean;

  /// Whether the file is there: a week with no entry has none.
  bool get hasFile => _etag != null;

  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    _saveTimer?.cancel();
    _draftTimer?.cancel();
    controller.dispose();
    super.dispose();
  }

  /// Reads the file, or reads it again when nothing waits to be saved.
  Future<void> open() => _loading ??= _read().whenComplete(() {
    _loading = null;
  });

  Future<void> _read() async {
    if (loaded && (dirty || saving)) return;
    final was = _etag;
    try {
      String text;
      String? etag;
      try {
        final c = await _repo().read(path, ifNoneMatch: was);
        text = utf8.decode(c.bytes, allowMalformed: true);
        etag = c.etag;
      } on FileNotFoundException {
        text = '';
      }
      var draft = loaded ? null : await _draft();
      if (draft != null && journalFileText(draft.text, monday) == text) {
        // It was saved, only not forgotten yet.
        draft = null;
        await _dropDraft();
      }
      // Written here, or saved, while the answer was on its way.
      if (_gone || (loaded && (dirty || saving || _etag != was))) return;
      loadError = null;
      if (!loaded || text != _file || etag != was) {
        _file = text;
        _etag = etag;
        if (draft != null) {
          _clean = text;
          _etag = draft.etag;
          _show(draft.text);
          _saveSoon();
        } else {
          _clean = text;
          _show(text);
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

  /// Shows [text], the caret where it was.
  void _show(String text) {
    final at = controller.selection.baseOffset.clamp(0, text.length);
    _seen = text;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at),
    );
  }

  /// Puts the caret under [day], with the day's heading added when it has
  /// none. The heading alone is not written to the file.
  void goTo(DateTime day) {
    if (!loaded) return;
    final wasDirty = dirty;
    final text = withDay(controller.text, monday, day);
    if (text != controller.text) {
      if (!wasDirty) _clean = text;
      _show(text);
    }
    controller.selection = TextSelection.collapsed(
      offset: endOfDay(text, monday, day),
    );
    _tell();
  }

  void _edited() {
    // The controller also tells of the caret moving.
    if (controller.text == _seen) return;
    _seen = controller.text;
    _draftTimer?.cancel();
    _draftTimer = Timer(_draftAfter, _keepDraft);
    if (!conflict) _saveSoon();
    _tell();
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(saveAfter, save);
  }

  /// Saves now what is not saved yet (⌘S, and by itself after a pause).
  Future<void> save() async {
    _saveTimer?.cancel();
    if (!loaded || conflict || !dirty) return;
    if (saving) return _saveSoon();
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
    try {
      final w = await _write(utf8.encode(out));
      _file = out;
      _etag = w.etag;
      _clean = text;
      saveError = null;
      // Written on during the save: the draft now stands on the new version.
      await (controller.text == text ? _dropDraft() : _keepDraft());
    } on FileChangedException {
      conflict = true;
    } on FileExistsException {
      conflict = true;
    } catch (e) {
      saveError = e;
    } finally {
      saving = false;
    }
    if (_gone) return;
    if (dirty && !conflict && saveError == null) _saveSoon();
    // Tried again by itself while the network is away.
    if (saveError is FilesUnavailableException) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(seconds: 15), save);
    }
    _tell();
  }

  Future<WrittenFile> _write(List<int> bytes) async {
    final repo = _repo();
    final etag = _etag;
    if (etag != null) return repo.replace(path, bytes, etag: etag);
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
    try {
      if (keepMine) {
        final name = baseTreeName(path).replaceFirst('.md', ' (kopia).md');
        await writeUnique(
          _repo(),
          FolderTarget(parentTreePath(path)),
          name,
          utf8.encode(controller.text),
        );
      }
      await _dropDraft();
      conflict = false;
      saveError = null;
      loaded = false;
      _etag = null;
      await _read();
    } catch (e) {
      saveError = e;
      _tell();
    }
  }

  Future<({String text, String? etag})?> _draft() async {
    try {
      final raw = (await _prefs()).getString(_draftKey);
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return (text: j['text'] as String, etag: j['etag'] as String?);
    } on Object {
      return null;
    }
  }

  Future<void> _keepDraft() async {
    if (_gone || !dirty) return;
    final raw = jsonEncode({'text': controller.text, 'etag': _etag});
    try {
      await (await _prefs()).setString(_draftKey, raw);
    } on Object {
      // No preferences: the save itself still runs.
    }
  }

  Future<void> _dropDraft() async {
    _draftTimer?.cancel();
    try {
      await (await _prefs()).remove(_draftKey);
    } on Object {
      // None was kept.
    }
  }
}
