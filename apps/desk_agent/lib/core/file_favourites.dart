import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One saved path of the tree (F10): a folder or a file, when it was saved and
/// when it was last opened.
@immutable
class FileFavourite {
  const FileFavourite({
    required this.path,
    required this.isDir,
    required this.added,
    this.visited,
  });

  final String path;
  final bool isDir;
  final DateTime added;

  /// The last time it was opened; null until then.
  final DateTime? visited;

  /// What orders the list: the last visit, else the saving.
  DateTime get recent => visited ?? added;

  FileFavourite visitedAt(DateTime t) =>
      FileFavourite(path: path, isDir: isDir, added: added, visited: t);

  Map<String, Object?> toJson() => {
    'path': path,
    'dir': isDir,
    'added': added.toIso8601String(),
    if (visited != null) 'visited': visited!.toIso8601String(),
  };

  static FileFavourite? fromJson(Object? j) {
    if (j is! Map) return null;
    final path = j['path'];
    final added = DateTime.tryParse('${j['added']}');
    if (path is! String || path.isEmpty || added == null) return null;
    return FileFavourite(
      path: path,
      isDir: j['dir'] == true,
      added: added,
      visited: DateTime.tryParse('${j['visited']}'),
    );
  }
}

/// The Ulubione of Pliki (F10; the owner's "lista zapisanych ścieżek … w
/// kolejności ostatnich odwiedzin"): saved by the star or ⌘D, newest visit
/// first, kept in the preferences of this Mac.
class FileFavouritesController extends StateNotifier<List<FileFavourite>> {
  FileFavouritesController(this._prefs, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const []) {
    _load();
  }

  static const prefsKey = 'desk_file_favourites';

  final Future<SharedPreferences> Function() _prefs;
  final DateTime Function() _now;

  /// Whether the list changed before the stored one was read: the stored one
  /// then does not overwrite it.
  bool _touched = false;

  Future<void> _load() async {
    try {
      final raw = (await _prefs()).getString(prefsKey);
      if (raw == null || !mounted || _touched) return;
      final list = [
        for (final j in jsonDecode(raw) as List) ?FileFavourite.fromJson(j),
      ];
      state = _sorted(list);
    } on Object {
      // No preferences or a broken value: no favourites.
    }
  }

  static List<FileFavourite> _sorted(List<FileFavourite> l) =>
      [...l]..sort((a, b) => b.recent.compareTo(a.recent));

  bool contains(String path) => state.any((f) => f.path == path);

  /// The star and ⌘D: saves the path, or takes it off the list.
  void toggle(String path, {required bool isDir}) {
    if (path.isEmpty) return;
    if (contains(path)) {
      remove(path);
      return;
    }
    _set([FileFavourite(path: path, isDir: isDir, added: _now()), ...state]);
  }

  void remove(String path) => _set(state.where((f) => f.path != path).toList());

  /// A saved path was opened: it goes to the top. Nothing for a path not saved,
  /// nor for the one already on top (a page built again).
  void visited(String path) {
    if (!contains(path) || (state.isNotEmpty && state.first.path == path)) {
      return;
    }
    _set([for (final f in state) f.path == path ? f.visitedAt(_now()) : f]);
  }

  void _set(List<FileFavourite> l) {
    _touched = true;
    state = _sorted(l);
    final raw = jsonEncode([for (final f in state) f.toJson()]);
    _prefs().then((p) => p.setString(prefsKey, raw)).catchError((_) => false);
  }
}

final fileFavouritesProvider =
    StateNotifierProvider<FileFavouritesController, List<FileFavourite>>(
      (ref) => FileFavouritesController(SharedPreferences.getInstance),
    );
