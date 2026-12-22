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
