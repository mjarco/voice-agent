import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';

/// The window's tabs as they are kept over a restart (Z2 D9, ADR-ARCH-021
/// §4): each tab's section, pages, back and forward, which one is shown,
/// and the closed ones ⇧⌘T brings back. Only what a page is written down
/// as ([PageRequest.toJson]) is kept; a page this version cannot read is
/// dropped, a tab with an unknown section starts on Dziś.
class SavedTabs {
  const SavedTabs({
    required this.tabs,
    this.active = 0,
    this.closed = const [],
  });

  final List<ViewSeed> tabs;
  final int active;
  final List<ViewSeed> closed;

  /// The key in the app's preferences. A change of the format takes a new
  /// key: the old one is then not read.
  static const prefsKey = 'desk_tabs_v1';

  Map<String, Object?> toJson() => {
    'tabs': [for (final t in tabs) seedToJson(t)],
    'active': active,
    'closed': [for (final t in closed) seedToJson(t)],
  };

  /// Null for what is not a kept set of tabs (nothing kept yet, damaged).
  static SavedTabs? fromJson(Object? json) {
    if (json is! Map) return null;
    final tabs = _seeds(json['tabs']);
    if (tabs.isEmpty) return null;
    final active = json['active'];
    return SavedTabs(
      tabs: tabs,
      active: active is int ? active.clamp(0, tabs.length - 1) : 0,
      closed: _seeds(json['closed']),
    );
  }

  /// [text] as kept in the preferences; null when unreadable.
  static SavedTabs? decode(String? text) {
    if (text == null) return null;
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  String encode() => jsonEncode(toJson());

  static List<ViewSeed> _seeds(Object? list) => [
    if (list is List)
      for (final t in list) ?seedFromJson(t),
  ];
}

Map<String, Object?> seedToJson(ViewSeed seed) => {
  'section': seed.section.name,
  'pages': [for (final p in seed.pages) p.toJson()],
  'back': [for (final s in seed.back) s.name],
  'forward': [
    for (final step in seed.forward)
      switch (step) {
        ForwardPage(:final page) => {'page': page.toJson()},
        ForwardSection(:final section) => {'section': section.name},
      },
  ],
};

ViewSeed? seedFromJson(Object? json) {
  if (json is! Map) return null;
  final section = _section(json['section']);
  // A section this version does not know: the tab opens on Dziś, without
  // that section's pages and steps (review of Z2, finding 9).
  final pages = section == null ? null : json['pages'];
  final back = json['back'];
  final forward = section == null ? null : json['forward'];
  return ViewSeed(
    section: section ?? DeskSection.dzis,
    pages: [
      if (pages is List)
        for (final p in pages) ?PageRequest.fromJson(p),
    ],
    back: [
      if (back is List)
        for (final s in back) ?_section(s),
    ],
    forward: [
      if (forward is List)
        for (final f in forward) ?_step(f),
    ],
  );
}

DeskSection? _section(Object? name) {
  for (final s in DeskSection.values) {
    if (s.name == name) return s;
  }
  return null;
}

ForwardStep? _step(Object? json) {
  if (json is! Map) return null;
  if (json.containsKey('page')) {
    final page = PageRequest.fromJson(json['page']);
    return page == null ? null : ForwardPage(page);
  }
  final section = _section(json['section']);
  return section == null ? null : ForwardSection(section);
}

/// Where the tabs are written. The app's is the preferences; none in tests
/// unless a test gives one.
abstract interface class TabsStore {
  Future<void> write(SavedTabs tabs);
}

class PrefsTabsStore implements TabsStore {
  PrefsTabsStore(this._prefs);

  final SharedPreferences _prefs;

  @override
  Future<void> write(SavedTabs tabs) =>
      _prefs.setString(SavedTabs.prefsKey, tabs.encode());
}

/// The tabs kept from the last run, read before the window opens (main);
/// null: a fresh window with one tab.
final savedTabsProvider = Provider<SavedTabs?>((ref) => null);

/// Where the tabs are kept as they change; null keeps nothing.
final tabsStoreProvider = Provider<TabsStore?>((ref) => null);
