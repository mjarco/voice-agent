import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart' show topRoute;

/// One entry in the full window's navigation rail. In core so both the shell
/// (app level) and the menu-bar popover (a feature) can name a section without
/// importing each other.
enum DeskSection {
  dzis('Dziś', Icons.today_outlined),
  agenda('Agenda', Icons.event_note_outlined),
  sprawy('Sprawy', Icons.topic_outlined),
  zakupy('Zakupy', Icons.shopping_cart_outlined),
  rozmowy('Rozmowy', Icons.forum_outlined),
  jedzenie('Jedzenie', Icons.restaurant_outlined),
  pinezki('Pinezki', Icons.push_pin_outlined),
  miejsca('Miejsca', Icons.place_outlined),
  pliki('Pliki', Icons.folder_outlined),
  wykresy('Wykresy', Icons.insights_outlined),
  finanse('Finanse', Icons.account_balance_wallet_outlined),
  dziennik('Dziennik', Icons.edit_note_outlined);

  const DeskSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// What a view (a tab, Z2) starts from: its section, the pages over it and
/// the sections ⌘[ goes back to. A new tab starts on Dziś with none; a tab
/// kept over a restart, or closed and opened again, starts where it was.
@immutable
class ViewSeed {
  const ViewSeed({
    this.section = DeskSection.dzis,
    this.pages = const [],
    this.back = const [],
    this.forward = const [],
  });

  final DeskSection section;

  /// The pages over [section]'s first screen, the bottom one first.
  final List<PageRequest> pages;

  /// The sections shown before, the newest last (A28 D3).
  final List<DeskSection> back;

  /// Where ⌘] goes, the next step last (Z2 D8).
  final List<ForwardStep> forward;
}

/// A step ⌘] goes forward to (Z2 D8): a page left by ⌘[, or a section left
/// for the one shown before.
@immutable
sealed class ForwardStep {
  const ForwardStep();
}

class ForwardPage extends ForwardStep {
  const ForwardPage(this.page);
  final PageRequest page;
}

class ForwardSection extends ForwardStep {
  const ForwardSection(this.section);
  final DeskSection section;
}

/// The steps ⌘] goes forward to, per tab (Z2 D8): ⌘[ adds the view it
/// leaves; going anywhere new (a page opened, a section picked) clears
/// them, as a browser's Forward.
class ForwardHistory {
  ForwardHistory([Iterable<ForwardStep> steps = const []]) {
    _steps.addAll(steps);
  }

  final List<ForwardStep> _steps = [];
  var _quiet = 0;

  static const _limit = 30;

  /// The steps, the next one last: what a tab keeps.
  List<ForwardStep> get entries => List.unmodifiable(_steps);

  bool get canGoForward => _steps.isNotEmpty;

  void _add(ForwardStep step) {
    _steps.add(step);
    if (_steps.length > _limit) _steps.removeAt(0);
  }

  /// Runs [moves] without them counting as going somewhere new: ⌘[ and ⌘]
  /// themselves, and a tab opening with its kept pages.
  void quietly(void Function() moves) {
    _quiet++;
    try {
      moves();
    } finally {
      _quiet--;
    }
  }

  /// The view went somewhere new: no forward any more.
  void _newPlace() {
    if (_quiet == 0) _steps.clear();
  }
}

final forwardHistoryProvider = Provider<ForwardHistory>(forwardHistory);

ForwardHistory forwardHistory(Ref ref) =>
    ForwardHistory(ref.read(viewSeedProvider).forward);

/// The seed of the view this provider scope draws (Z2): overridden per tab.
final viewSeedProvider = Provider<ViewSeed>((ref) => const ViewSeed());

/// The name of a file with unsaved edits on a page of the shown section
/// (F5), null when none: [selectSection] refuses to leave the section while
/// it is set, as Back asks first. Per tab: ⌘W refuses to close a tab while
/// its own is set (Z2 D5). The newest of [unsavedEditsProvider].
final unsavedEditProvider = Provider<String?>(unsavedEdit);

String? unsavedEdit(Ref ref) =>
    ref.watch(unsavedEditsProvider).values.lastOrNull;

/// The unsaved edits of a tab's pages, by the page that holds each (Z8 D3): a
/// page saved over another with its own edit leaves that one guarded.
final unsavedEditsProvider = StateProvider<Map<Object, String>>(
  (ref) => const {},
);

/// Says that [page] holds unsaved edits of [name], or with null none.
void markUnsaved(
  StateController<Map<Object, String>> edits,
  Object page,
  String? name,
) {
  if (!edits.mounted) return;
  edits.state = {
    for (final e in edits.state.entries)
      if (!identical(e.key, page)) e.key: e.value,
    page: ?name,
  };
}

/// Which section is selected in the rail.
final selectedSectionProvider = StateProvider<DeskSection>(initialSection);

/// The section a view starts on: its seed's.
DeskSection initialSection(Ref ref) => ref.read(viewSeedProvider).section;

/// The navigator of each section's area (A18 D1). A page a section opens (a
/// thread, a matter, a routine, a diet page, Settings) goes onto it, so the
/// rail stays beside the page. The shell shows the selected section's
/// navigator only: switching sections drops the pages of the one left, and
/// the section comes back fresh, as before. One key per section, held per
/// [ProviderScope] (per tab, Z2); a shortcut that goes back from a page
/// (A24) pops [currentSectionNavigator].
final sectionNavigatorKeysProvider =
    Provider<Map<DeskSection, GlobalKey<NavigatorState>>>(sectionNavigatorKeys);

Map<DeskSection, GlobalKey<NavigatorState>> sectionNavigatorKeys(Ref ref) => {
  for (final s in DeskSection.values)
    s: GlobalKey<NavigatorState>(debugLabel: 'section ${s.name}'),
};

/// The pages each section's navigator holds, as their requests (Z2 D3): an
/// observer per section, given to its navigator, so a tab can say which
/// pages it shows and keep them. A route pushed without a request (a form)
/// ends the list: the pages above it cannot be rebuilt without it.
class SectionPages extends ChangeNotifier {
  SectionPages([ForwardHistory? forward]) : _forward = forward;

  final ForwardHistory? _forward;
  final Map<DeskSection, _PagesObserver> _observers = {};

  /// The observer of [section]'s navigator.
  NavigatorObserver observerOf(DeskSection section) =>
      _observers.putIfAbsent(section, () => _PagesObserver(_pushed));

  void _pushed(bool fresh) {
    // A page opened is somewhere new: ⌘] has nowhere to go (Z2 D8).
    if (fresh) _forward?._newPlace();
    notifyListeners();
  }

  /// A page changed what it is (a draft named by PA): the tab writes its
  /// pages down again.
  void renamed() => notifyListeners();

  /// The pages over [section]'s first screen, the bottom one first.
  List<PageRequest> of(DeskSection section) =>
      _observers[section]?.pages ?? const [];
}

class _PagesObserver extends NavigatorObserver {
  _PagesObserver(this._onChange);

  /// Told of every change; true for a page pushed over another.
  final void Function(bool pushed) _onChange;

  void _changed() => _onChange(false);
  final List<Route<Object?>> _routes = [];

  List<PageRequest> get pages {
    final out = <PageRequest>[];
    for (final r in _routes.skip(1)) {
      final p = pageRequestOf(r);
      if (p == null) break;
      out.add(p);
    }
    return out;
  }

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) {
    // A navigator built again (its section shown again) starts afresh.
    if (previousRoute == null) _routes.clear();
    _routes.add(route);
    // Only a page is somewhere new: a menu or a dropdown pushed over a page
    // keeps ⌘] (review of Z2, finding 4).
    _onChange(previousRoute != null && pageRequestOf(route) != null);
  }

  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) {
    _routes.remove(route);
    _changed();
  }

  @override
  void didRemove(Route<Object?> route, Route<Object?>? previousRoute) {
    _routes.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<Object?>? newRoute, Route<Object?>? oldRoute}) {
    final i = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute != null) {
      if (i < 0) {
        _routes.add(newRoute);
      } else {
        _routes[i] = newRoute;
      }
    } else if (i >= 0) {
      _routes.removeAt(i);
    }
    _changed();
  }
}

final sectionPagesProvider = Provider<SectionPages>(sectionPages);

SectionPages sectionPages(Ref ref) {
  final pages = SectionPages(ref.read(forwardHistoryProvider));
  ref.onDispose(pages.dispose);
  return pages;
}

/// The pages a view kept (its seed's) for its section's navigator, given
/// once: the first navigator of that section opens with them (Z2 D7).
class PendingPages {
  PendingPages(this._seed);

  ViewSeed? _seed;

  /// The seed whose pages are not pushed yet: its tab not shown since it
  /// opened.
  ViewSeed? get waiting => _seed;

  List<PageRequest> take(DeskSection section) {
    final seed = _seed;
    _seed = null;
    if (seed == null || seed.section != section) return const [];
    return seed.pages;
  }
}

final pendingPagesProvider = Provider<PendingPages>(pendingPages);

PendingPages pendingPages(Ref ref) => PendingPages(ref.read(viewSeedProvider));

/// The navigator of the selected section, once it is built.
NavigatorState? currentSectionNavigator(WidgetRef ref) => ref
    .read(sectionNavigatorKeysProvider)[ref.read(selectedSectionProvider)]
    ?.currentState;

/// Whether an unsaved edit keeps the section shown; says so when it does. A
/// switch drops the section's pages, and the text with them (F5): the macOS
/// menu takes Ctrl+S (Sprawy) before the editor sees it. So does the section
/// shown, going back to its first screen (Z8 D3).
bool _unsavedStays(WidgetRef ref) {
  final unsaved = ref.read(unsavedEditProvider);
  if (unsaved == null) return false;
  ref.read(scaffoldMessengerKeyProvider).currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          'Najpierw zapisz albo zakończ edycję: $unsaved. '
          'Zmiany przepadłyby przy przejściu do sekcji.',
        ),
      ),
    );
  return true;
}

/// Picks [section] in the rail. The section already shown goes back to its
/// first screen (A18 D1). Used by the rail and by the shortcuts ⌘1…⌘8 and
/// the Ctrl+letter family (A24).
void selectSection(WidgetRef ref, DeskSection section) {
  if (_unsavedStays(ref)) return;
  if (section == ref.read(selectedSectionProvider)) {
    currentSectionNavigator(ref)?.popUntil((route) => route.isFirst);
    return;
  }
  ref.read(selectedSectionProvider.notifier).state = section;
}

/// The sections shown before the one shown now, newest last (A28 D3): ⌘[ on
/// a section's first screen goes back to the section left, as a browser's
/// Back does. Fed by every change of [selectedSectionProvider], whoever makes
/// it (the rail, a key, a notification, a talk opened elsewhere).
class SectionHistory {
  SectionHistory([Iterable<DeskSection> back = const []]) {
    _back.addAll(back);
  }

  final List<DeskSection> _back = [];
  bool _returning = false;

  /// The sections to go back to, the newest last: what a tab keeps.
  List<DeskSection> get entries => List.unmodifiable(_back);

  static const _limit = 30;

  void _changed(DeskSection? from, DeskSection to) {
    if (from == null || from == to) return;
    if (_returning) {
      _returning = false;
      return;
    }
    _back.add(from);
    if (_back.length > _limit) _back.removeAt(0);
  }

  /// The section to go back to from [shown], taken off the list; null when
  /// there is none.
  DeskSection? _takeBack(DeskSection shown) {
    while (_back.isNotEmpty) {
      final s = _back.removeLast();
      if (s != shown) return s;
    }
    return null;
  }

  bool canGoBack(DeskSection shown) => _back.any((s) => s != shown);
}

final sectionHistoryProvider = Provider<SectionHistory>(sectionHistory);

SectionHistory sectionHistory(Ref ref) {
  final history = SectionHistory(ref.read(viewSeedProvider).back);
  final forward = ref.read(forwardHistoryProvider);
  ref.listen<DeskSection>(selectedSectionProvider, (from, to) {
    // A section picked is somewhere new; ⌘[ and ⌘] move quietly.
    if (from != to) forward._newPlace();
    history._changed(from, to);
  });
  return history;
}

/// Back to the previous view (⌘[, the mouse's back button; A28 D3): the page
/// under the one shown in the section, else the section shown before. True
/// when there was somewhere to go.
bool goBack(WidgetRef ref) {
  final forward = ref.read(forwardHistoryProvider);
  final navigator = currentSectionNavigator(ref);
  if (navigator != null && navigator.canPop()) {
    // ⌘] opens the page again, once it is really left (Z2 D8).
    final route = topRoute(navigator);
    final page = pageRequestOf(route)?.lasting;
    navigator.maybePop().then((_) {
      // Still there when it asks about its unsaved edits first.
      if (page != null && !(route?.isActive ?? false)) forward._add(ForwardPage(page));
    });
    return true;
  }
  if (_unsavedStays(ref)) return true;
  final history = ref.read(sectionHistoryProvider);
  final shown = ref.read(selectedSectionProvider);
  final previous = history._takeBack(shown);
  if (previous == null) return false;
  history._returning = true;
  forward.quietly(
    () => ref.read(selectedSectionProvider.notifier).state = previous,
  );
  forward._add(ForwardSection(shown));
  return true;
}

/// Forward to the view ⌘[ left (⌘], the mouse's forward button; Z2 D8),
/// in the tab shown. True when there was somewhere to go.
bool goForward(WidgetRef ref) {
  final forward = ref.read(forwardHistoryProvider);
  if (!forward.canGoForward) return false;
  if (forward._steps.last is ForwardSection && _unsavedStays(ref)) return true;
  final step = forward._steps.removeLast();
  forward.quietly(() {
    switch (step) {
      case ForwardSection(:final section):
        ref.read(selectedSectionProvider.notifier).state = section;
      case ForwardPage(:final page):
        requestPage(ref, page);
    }
  });
  return true;
}

/// The app's root navigator, where dialogs open over the whole window. The
/// shortcuts read it to know a dialog is open (A24).
final rootNavigatorKeyProvider = Provider<GlobalKey<NavigatorState>>(
  (ref) => GlobalKey<NavigatorState>(debugLabel: 'root'),
);

/// The app's messenger, for what a shortcut says (⌘⇧C: "Skopiowano").
final scaffoldMessengerKeyProvider =
    Provider<GlobalKey<ScaffoldMessengerState>>(
      (ref) => GlobalKey<ScaffoldMessengerState>(debugLabel: 'messenger'),
    );

/// A page whose thing is gone (a matter deleted, a file moved, a talk PA no
/// longer has) leaves for its section's first screen and says so (Z2 D7):
/// a tab kept over a restart may hold such a page.
void fallBackToSection(
  BuildContext context,
  WidgetRef ref, {
  String what = 'tego, co było otwarte',
}) {
  // Only this page leaves, and only while it is there: a page closed by its
  // own Usuń is already leaving, and the pages under it stay (review of Z2,
  // finding 1).
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive || route.isFirst) return;
  final navigator = Navigator.of(context);
  if (route.isCurrent) {
    navigator.pop();
  } else {
    navigator.removeRoute(route);
  }
  // A hidden tab's page leaves quietly: the message would show in the tab
  // shown, about something not on the screen.
  if (!TickerMode.valuesOf(context).enabled) return;
  ref.read(scaffoldMessengerKeyProvider).currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Nie ma już $what.')));
}
