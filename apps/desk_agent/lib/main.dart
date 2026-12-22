import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/features/agenda/agenda_screen.dart';
import 'package:desk_agent/features/conversations/conversations_screen.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';
import 'package:desk_agent/features/matters/matters_screen.dart';
import 'package:desk_agent/features/pins/pins_screen.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/features/shopping/shopping_screen.dart';
import 'package:desk_agent/features/today/today_screen.dart';

void main() {
  runApp(const ProviderScope(child: DeskAgentApp()));
}

/// The desk-agent window. A desktop (macOS/Linux) client of personal-agent that
/// reuses the shared domain in `package:pa_core`. See
/// docs/explorations/2026-11/27-pa-macos-app/ (stage A3). The sections are
/// placeholders here (A3 D1, the shell); later slices wire each to pa_core.
class DeskAgentApp extends StatelessWidget {
  const DeskAgentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'desk-agent',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3B5BDB)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3B5BDB),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

/// One entry in the navigation rail.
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

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedSectionProvider);
    return Scaffold(
      body: Row(
        children: [
          // The rail scrolls when the window is too short for all eight
          // sections plus the settings button, so the button is always
          // reachable. IntrinsicHeight lets the trailing Expanded still push
          // it to the bottom when there is room.
          LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    selectedIndex: selected.index,
                    onDestinationSelected: (i) => ref
                        .read(selectedSectionProvider.notifier)
                        .state = DeskSection.values[i],
                    labelType: NavigationRailLabelType.all,
                    leading: _RailLeading(),
                    trailing: Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: IconButton(
                            tooltip: 'Ustawienia',
                            icon: const Icon(Icons.settings_outlined),
                            onPressed: () => _openSettings(context),
                          ),
                        ),
                      ),
                    ),
                    destinations: [
                      for (final s in DeskSection.values)
                        NavigationRailDestination(
                          icon: Icon(s.icon),
                          label: Text(s.label),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: _sectionBody(context, selected)),
        ],
      ),
    );
  }

  Widget _sectionBody(BuildContext context, DeskSection section) {
    switch (section) {
      case DeskSection.dzis:
        return TodayScreen(onOpenSettings: () => _openSettings(context));
      case DeskSection.agenda:
        return AgendaScreen(onOpenSettings: () => _openSettings(context));
      case DeskSection.sprawy:
        return MattersScreen(onOpenSettings: () => _openSettings(context));
      case DeskSection.zakupy:
        return ShoppingScreen(onOpenSettings: () => _openSettings(context));
      case DeskSection.rozmowy:
        return ConversationsScreen(onOpenSettings: () => _openSettings(context));
      case DeskSection.jedzenie:
        return DietScreen(onOpenSettings: () => _openSettings(context));
      case DeskSection.pinezki:
        return PinsScreen(onOpenSettings: () => _openSettings(context));
      default:
        return SectionPlaceholder(section: section);
    }
  }
}

void _openSettings(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
  );
}

class _RailLeading extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Icon(Icons.hub_outlined, size: 28),
    );
  }
}

/// A stand-in body until the section is wired to pa_core in a later slice.
class SectionPlaceholder extends StatelessWidget {
  const SectionPlaceholder({super.key, required this.section});

  final DeskSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(section.icon, size: 48, color: theme.colorScheme.primary),
          const SizedBox(height: 12),
          Text(section.label, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            'Wkrótce — ta sekcja zostanie podłączona do personal-agent.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}
