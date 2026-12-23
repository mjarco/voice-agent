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
  miejsca('Miejsca', Icons.place_outlined);

  const DeskSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Which section is selected in the rail.
final selectedSectionProvider =
    StateProvider<DeskSection>((ref) => DeskSection.dzis);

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
