import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  finanse('Finanse', Icons.account_balance_wallet_outlined);

  const DeskSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The name of a file with unsaved edits on a page of the shown section
/// (F5), null when none: [selectSection] refuses to leave the section while
/// it is set, as Back asks first.
final unsavedEditProvider = StateProvider<String?>((ref) => null);

/// Which section is selected in the rail.
final selectedSectionProvider = StateProvider<DeskSection>(
  (ref) => DeskSection.dzis,
);

/// The navigator of each section's area (A18 D1). A page a section opens (a
/// thread, a matter, a routine, a diet page, Settings) goes onto it, so the
/// rail stays beside the page. The shell shows the selected section's
/// navigator only: switching sections drops the pages of the one left, and
/// the section comes back fresh, as before. One key per section, held per
/// [ProviderScope]; a shortcut that goes back from a page (A24) pops
/// [currentSectionNavigator].
final sectionNavigatorKeysProvider =
    Provider<Map<DeskSection, GlobalKey<NavigatorState>>>(
      (ref) => {
        for (final s in DeskSection.values)
          s: GlobalKey<NavigatorState>(debugLabel: 'section ${s.name}'),
      },
    );

/// The navigator of the selected section, once it is built.
NavigatorState? currentSectionNavigator(WidgetRef ref) => ref
    .read(sectionNavigatorKeysProvider)[ref.read(selectedSectionProvider)]
    ?.currentState;

/// Picks [section] in the rail. The section already shown goes back to its
/// first screen (A18 D1). Used by the rail and by the shortcuts ⌘1…⌘8 and
/// the Ctrl+letter family (A24).
void selectSection(WidgetRef ref, DeskSection section) {
  final unsaved = ref.read(unsavedEditProvider);
  if (unsaved != null && section != ref.read(selectedSectionProvider)) {
    // A switch drops the section's pages, and the text with them (F5): the
    // macOS menu takes Ctrl+S (Sprawy) before the editor sees it.
    ref.read(scaffoldMessengerKeyProvider).currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Najpierw zapisz albo zakończ edycję: $unsaved. '
            'Zmiany przepadłyby przy zmianie sekcji.',
          ),
        ),
      );
    return;
  }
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
  final List<DeskSection> _back = [];
  bool _returning = false;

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

final sectionHistoryProvider = Provider<SectionHistory>((ref) {
  final history = SectionHistory();
  ref.listen<DeskSection>(
    selectedSectionProvider,
    (from, to) => history._changed(from, to),
  );
  return history;
});

/// Back to the previous view (⌘[, the mouse's back button; A28 D3): the page
/// under the one shown in the section, else the section shown before. True
/// when there was somewhere to go.
bool goBack(WidgetRef ref) {
  final navigator = currentSectionNavigator(ref);
  if (navigator != null && navigator.canPop()) {
    navigator.maybePop();
    return true;
  }
  final history = ref.read(sectionHistoryProvider);
  final previous = history._takeBack(ref.read(selectedSectionProvider));
  if (previous == null) return false;
  history._returning = true;
  ref.read(selectedSectionProvider.notifier).state = previous;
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
  Navigator.of(context).popUntil((route) => route.isFirst);
  ref.read(scaffoldMessengerKeyProvider).currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Nie ma już $what.')));
}
