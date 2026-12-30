import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/core/tabs/saved_tabs.dart';

/// One tab of the window (Z2, ADR-ARCH-021): the whole view with the rail,
/// its own section, the pages over it, its back history and its unsaved
/// edit. It owns a child of the app's provider container that overrides the
/// view's providers ([viewScopedOverrides]); everything else (the data) is
/// read from the app's container and shared by all tabs.
class DeskTab {
  DeskTab._(this.id, this.container, this.seed);

  final String id;
  final ProviderContainer container;

  /// What it started from.
  final ViewSeed seed;

  /// Whether it has been shown since the start: a tab is built the first
  /// time it is shown, then kept.
  bool built = false;

  /// Its focus, given back when it is shown again.
  final FocusScopeNode focus = FocusScopeNode(debugLabel: 'tab');

  /// The section it shows now.
  DeskSection get section => container.read(selectedSectionProvider);

  /// The pages over its section's first screen, the bottom one first. A
  /// tab not shown yet since a restart still has its kept ones (Z2 D9).
  List<PageRequest> get pages {
    final waiting = container.read(pendingPagesProvider).waiting;
    if (waiting != null && waiting.section == section) return waiting.pages;
    return container.read(sectionPagesProvider).of(section);
  }

  /// The name of the file it has unsaved edits in, null when none.
  String? get unsavedEdit => container.read(unsavedEditProvider);

  /// What it is now, to keep or to open again: its pages without what is
  /// only for the moment, so opening it again sends nothing a second time.
  ViewSeed get snapshot => ViewSeed(
    section: section,
    pages: [for (final p in pages) p.lasting],
    back: container.read(sectionHistoryProvider).entries,
    forward: container.read(forwardHistoryProvider).entries,
  );
}

/// The providers of one view, each tab its own (ADR-ARCH-021 §1). A provider
/// that reads one of these must be listed too, or Riverpod mounts it on the
/// app's container, where it reads the app's unused copy.
List<Override> viewScopedOverrides(ViewSeed seed, String tabId) => [
  viewSeedProvider.overrideWithValue(seed),
  currentTabIdProvider.overrideWithValue(tabId),
  selectedSectionProvider.overrideWith(initialSection),
  sectionNavigatorKeysProvider.overrideWith(sectionNavigatorKeys),
  sectionHistoryProvider.overrideWith(sectionHistory),
  forwardHistoryProvider.overrideWith(forwardHistory),
  sectionPagesProvider.overrideWith(sectionPages),
  pendingPagesProvider.overrideWith(pendingPages),
  unsavedEditsProvider.overrideWith((ref) => const {}),
  unsavedEditProvider.overrideWith(unsavedEdit),
  pageRequestProvider.overrideWith((ref) => null),
  shortcutTargetsProvider.overrideWith((ref) => ShortcutTargets()),
  openConversationProvider.overrideWith((ref) => null),
];

/// The id of the tab this provider scope belongs to; null outside the tabs
/// (a widget test of one screen).
final currentTabIdProvider = Provider<String?>((ref) => null);

/// The window's tabs, in their order, and the one shown.
class DeskTabs extends ChangeNotifier {
  DeskTabs(
    this._root, {
    List<ViewSeed> tabs = const [],
    int active = 0,
    List<ViewSeed> closed = const [],
    TabsStore? store,
  }) : _store = store,
       _arm = _root.read(newTabArmProvider) {
    for (final seed in tabs.isEmpty ? const [ViewSeed()] : tabs) {
      _tabs.add(_make(seed));
    }
    _active = active.clamp(0, _tabs.length - 1);
    _tabs[_active].built = true;
    _closed.addAll(closed.take(closedLimit));
    if (_store != null) addListener(_keep);
    _arm.opener = openBehind;
  }

  /// A ⌘-click or ⌘↩ (Z2 D10): [request] in a new tab next to the shown
  /// one, not shown, as a browser's ⌘-click. It starts as the shown tab is,
  /// with [request] on top, so Back there leads to where the row was.
  DeskTab openBehind(PageRequest request) {
    final from = active;
    return open(
      ViewSeed(
        section: from.section,
        pages: [for (final p in from.pages) p.lasting, request.lasting],
      ),
      false,
    );
  }

  /// The tabs as read back from [SavedTabs] (Z2 D9).
  DeskTabs.restored(ProviderContainer root, SavedTabs? saved, TabsStore? store)
    : this(
        root,
        tabs: saved?.tabs ?? const [],
        active: saved?.active ?? 0,
        closed: saved?.closed ?? const [],
        store: store,
      );

  final TabsStore? _store;
  final NewTabArm _arm;
  Timer? _keepTimer;

  /// How long after a change the tabs are written: a burst of changes (a
  /// tab opening with its pages) is written once.
  static const keepDelay = Duration(milliseconds: 500);

  void _keep() {
    _keepTimer?.cancel();
    _keepTimer = Timer(keepDelay, keepNow);
  }

  /// Writes the tabs now (also on the app's quit).
  Future<void> keepNow() async {
    _keepTimer?.cancel();
    _keepTimer = null;
    if (_disposed) return;
    await _store?.write(saved);
  }

  /// What is kept of the tabs now.
  SavedTabs get saved => SavedTabs(
    tabs: [for (final t in _tabs) t.snapshot],
    active: _active,
    closed: List.of(_closed),
  );

  final ProviderContainer _root;
  final List<DeskTab> _tabs = [];

  /// The tabs closed, the last one last, for ⇧⌘T (Z2 D6).
  final List<ViewSeed> _closed = [];

  /// How many closed tabs ⇧⌘T can bring back.
  static const closedLimit = 10;

  /// The closed tabs, the last closed last.
  List<ViewSeed> get closed => List.unmodifiable(_closed);
  late int _active;
  var _nextId = 0;
  bool _disposed = false;

  List<DeskTab> get tabs => List.unmodifiable(_tabs);
  int get activeIndex => _active;
  DeskTab get active => _tabs[_active];

  DeskTab _make(ViewSeed seed) {
    final id = 'tab-${_nextId++}';
    final container = ProviderContainer(
      parent: _root,
      overrides: viewScopedOverrides(seed, id),
    );
    final tab = DeskTab._(id, container, seed);
    // A change of what a tab shows renames it in the tab bar.
    container.listen<DeskSection>(
      selectedSectionProvider,
      (_, _) => _changed(),
    );
    container.read(sectionPagesProvider).addListener(_changed);
    return tab;
  }

  var _changePending = false;

  /// A tab's section or pages changed. Told after the build that changed
  /// them (a navigator built with a tab's pages pushes them while building).
  void _changed() {
    if (_disposed || _changePending) return;
    _changePending = true;
    scheduleMicrotask(() {
      _changePending = false;
      if (!_disposed) notifyListeners();
    });
  }

  /// The tab [id], null when it is closed.
  DeskTab? byId(String? id) {
    for (final t in _tabs) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Opens a tab on [seed] next to the one shown; shows it unless
  /// [activate] is false (a tab opened behind, Z2 D8).
  DeskTab open([ViewSeed seed = const ViewSeed(), bool activate = true]) {
    final tab = _make(seed);
    _tabs.insert(_active + 1, tab);
    if (activate) {
      _show(_active + 1);
    } else {
      notifyListeners();
    }
    return tab;
  }

  /// Shows [section] for something from outside the window's view (the
  /// popover's "go on", a reminder's tap; Z2 D11): in the shown tab, unless
  /// it has an unsaved edit a switch would drop, then in a new tab, shown.
  /// The container of the tab it is shown in.
  ProviderContainer showSection(DeskSection section) {
    var tab = active;
    if (tab.unsavedEdit != null) tab = open(ViewSeed(section: section));
    tab.container.read(selectedSectionProvider.notifier).state = section;
    return tab.container;
  }

  /// Shows the tab at [index].
  void activate(int index) {
    if (index < 0 || index >= _tabs.length || index == _active) return;
    _show(index);
  }

  void _show(int index) {
    _active = index;
    _tabs[index].built = true;
    notifyListeners();
  }

  /// The next tab, round (⌘⇧]).
  void next() => activate((_active + 1) % _tabs.length);

  /// The previous tab, round (⌘⇧[).
  void previous() => activate((_active - 1 + _tabs.length) % _tabs.length);

  /// Closes [tab]; the one to its right is shown, else the one to its left.
  /// The last tab is never closed: false then.
  bool close(DeskTab tab) {
    final i = _tabs.indexOf(tab);
    if (i < 0 || _tabs.length == 1) return false;
    _closed.add(tab.snapshot);
    if (_closed.length > closedLimit) _closed.removeAt(0);
    _tabs.removeAt(i);
    if (_active > i || _active == _tabs.length) _active--;
    _tabs[_active].built = true;
    notifyListeners();
    // After the frame that drops its widgets.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      tab.container.dispose();
      tab.focus.dispose();
    });
    return true;
  }

  /// ⇧⌘T: the tab closed last opens again, next to the one shown, with its
  /// section and pages; null when none was closed.
  DeskTab? reopen() {
    if (_closed.isEmpty) return null;
    return open(_closed.removeLast());
  }

  /// Closes [tab] as ⌘W and its × ask (Z2 D5): not while it has an unsaved
  /// edit, which would be lost, as a switch of sections refuses (F5); never
  /// the last tab. True when it closed.
  bool closeAsked(DeskTab tab) {
    final unsaved = tab.unsavedEdit;
    if (unsaved != null) {
      _root.read(scaffoldMessengerKeyProvider).currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Najpierw zapisz albo zakończ edycję: $unsaved. '
              'Zmiany przepadłyby przy zamknięciu zakładki.',
            ),
          ),
        );
      return false;
    }
    return close(tab);
  }

  @override
  void dispose() {
    if (_arm.opener == openBehind) _arm.opener = null;
    _keepTimer?.cancel();
    _disposed = true;
    for (final t in _tabs) {
      t.container.dispose();
      t.focus.dispose();
    }
    super.dispose();
  }
}

final deskTabsProvider = ChangeNotifierProvider<DeskTabs>(
  (ref) => DeskTabs.restored(
    ref.container,
    ref.read(savedTabsProvider),
    ref.read(tabsStoreProvider),
  ),
);

/// The container of the tab shown: what the window's keys, the menu bar and
/// the dialogs act on. For code outside the widgets (a provider) and tests.
ProviderContainer activeTabContainer(ProviderContainer root) =>
    root.read(deskTabsProvider).active.container;
