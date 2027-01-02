import 'dart:async' show scheduleMicrotask;
import 'dart:io' show Platform;

import 'package:flutter/gestures.dart'
    show kBackMouseButton, kForwardMouseButton, kPrimaryMouseButton;
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/app/desk_menu_bar.dart';
import 'package:desk_agent/app/desk_pages.dart';
import 'package:desk_agent/app/desk_tab_bar.dart';
import 'package:desk_agent/app/desk_tabs_view.dart';
import 'package:desk_agent/app/desk_selection.dart';
import 'package:desk_agent/app/focus_ring.dart';
import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/core/login_item/login_item.dart';
import 'package:desk_agent/core/menu_bar/menu_bar_presence.dart';
import 'package:desk_agent/core/menu_bar/window_mode.dart';
import 'package:desk_agent/core/desk_messenger.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/notifications/notification_providers.dart';
import 'package:desk_agent/core/openings/openings_providers.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/desk_shortcuts.dart';
import 'package:desk_agent/core/tabs/saved_tabs.dart';
import 'package:desk_agent/core/text_size.dart';
import 'package:desk_agent/features/agenda/agenda_screen.dart';
import 'package:desk_agent/features/common/mention_text.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversations_screen.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';
import 'package:desk_agent/features/files/favourites_panel.dart';
import 'package:desk_agent/features/charts/charts_screen.dart';
import 'package:desk_agent/features/finance/finance_screen.dart';
import 'package:desk_agent/features/files/files_screen.dart';
import 'package:desk_agent/features/journal/journal_screen.dart';
import 'package:desk_agent/features/matters/matters_screen.dart';
import 'package:desk_agent/features/menu_bar/menu_bar_popover.dart';
import 'package:desk_agent/features/pins/pins_screen.dart';
import 'package:desk_agent/features/places/places_screen.dart';
import 'package:desk_agent/features/shopping/shopping_screen.dart';
import 'package:desk_agent/features/today/today_screen.dart';

// DeskSection and selectedSectionProvider live in core/navigation.dart; keep
// them importable from main.dart for existing callers and tests.
export 'package:desk_agent/core/navigation.dart'
    show DeskSection, selectedSectionProvider;

bool get _isDesktop =>
    Platform.isMacOS || Platform.isLinux || Platform.isWindows;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_isDesktop) {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(1180, 800),
      center: true,
      title: 'desk-agent',
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      // Started at login (A8): only the menu-bar icon, no window.
      if (launchedAtLogin) return;
      await windowManager.show();
      await windowManager.focus();
    });
  }
  // The tabs of the last run (Z2 D9), read before the window is built.
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        savedTabsProvider.overrideWithValue(
          SavedTabs.decode(prefs.getString(SavedTabs.prefsKey)),
        ),
        tabsStoreProvider.overrideWithValue(PrefsTabsStore(prefs)),
        openingsLogProvider.overrideWith(
          (ref) => startOpeningsLog(ref, ref.watch(deskOpeningsPortProvider)),
        ),
      ],
      child: const DeskAgentApp(),
    ),
  );
}

/// The desk-agent window. A desktop (macOS/Linux) client of personal-agent that
/// reuses the shared domain in `package:pa_core`. See
/// docs/explorations/2026-11/27-pa-macos-app/ (stage A3). The sections are
/// placeholders here (A3 D1, the shell); later slices wire each to pa_core.
class DeskAgentApp extends ConsumerWidget {
  const DeskAgentApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'desk-agent',
      navigatorKey: ref.watch(rootNavigatorKeyProvider),
      debugShowCheckedModeBanner: false,
      // The desk speaks Polish: the date and time pickers, Cancel / OK and
      // the tooltips too (A10 D3).
      locale: const Locale('pl'),
      supportedLocales: const [Locale('pl')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3B5BDB)),
        useMaterial3: true,
        pageTransitionsTheme: deskPageTransitionsTheme,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3B5BDB),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        pageTransitionsTheme: deskPageTransitionsTheme,
      ),
      // ⌘+ ⌘− ⌘0: the text's size over the system's (A28 D2).
      builder: (context, child) {
        final scale = ref.watch(textSizeProvider);
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(media.textScaler.scale(1) * scale),
          ),
          // Above the navigator, so dialogs have them too (A29): the
          // focus ring, and ⌘L / ⌘↩ in a dialog.
          // The shown tab's providers over the root navigator: the keys,
          // the menu bar, the popover and the dialogs act on it (Z2 D3).
          child: ActiveTabScope(
            child: DialogKeys(
              child: FocusRing(
                // Every message of the window, one line bottom right (Z7 D3).
                child: DeskMessenger(
                  key: ref.watch(scaffoldMessengerKeyProvider),
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      },
      // Not `home`: a home route is a MaterialPageRoute, built through the
      // theme's page transitions, which give each page its selection area
      // (A34 D1). One around the whole window would sit above DeskKeys and
      // the rail, and a click held on a page's text would take the keys.
      onGenerateRoute: (_) =>
          PageRouteBuilder<void>(pageBuilder: (_, _, _) => const RootWindow()),
    );
  }
}

/// The single window's content. A desk-agent lives in the menu bar (A4): the
/// tray presence ([menuBarPresenceProvider]) swaps the window between the small
/// [MenuBarPopover] and the full [HomeShell] through [windowModeProvider].
class RootWindow extends ConsumerWidget {
  const RootWindow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Create the tray presence and keep its icon in step with the day.
    ref.watch(menuBarPresenceProvider);
    // Openings that waited on the device go out at the start.
    ref.watch(openingsLogProvider);
    // Keep agenda reminders reconciled with the OS notification queue (A6).
    ref.watch(deskReminderSchedulerProvider);
    // Start at login: on once at the first run, then as Settings says (A8).
    ref.watch(loginItemControllerProvider);
    // What changes in personal-agent elsewhere (the agent, the phone) is
    // read again on screen (its ADR-API-161).
    ref.watch(paChangesListenerProvider);
    final mode = ref.watch(windowModeProvider);
    final full = mode == DeskWindowMode.full;
    // The full shell keeps its own navigator, so a page opened in it (a
    // thread, a routine, Settings) stays in the shell: the popover is never
    // drawn under it, and the page is still there when the full window comes
    // back (A15 D6). The shell lives on, hidden, while the popover shows; the
    // popover is built fresh each time (A4 D4).
    // The desk's keyboard shortcuts cover the whole window, the popover too
    // (A24 D1), and the macOS menu bar lists them (D2).
    return DeskKeys(
      child: DeskMenuBar(
        child: Stack(
          children: [
            Offstage(
              offstage: !full,
              child: TickerMode(enabled: full, child: const _ShellNavigator()),
            ),
            if (!full) const MenuBarPopover(),
          ],
        ),
      ),
    );
  }
}

/// The full window's own navigator, with [HomeShell] at its root. Pages open
/// in the section's navigator inside the shell (A18 D1); this one stays as the
/// guard of A15 D6, so nothing pushed from the shell ever reaches the root
/// navigator under the popover.
class _ShellNavigator extends StatelessWidget {
  const _ShellNavigator();

  @override
  Widget build(BuildContext context) {
    return Navigator(
      // Not a MaterialPageRoute: the rail is not a page whose text selects
      // (A34 D1, DeskPageTransitions); the first route never animates.
      onGenerateRoute: (_) => PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => TabbedShell(
          bar: const _TabBar(),
          shell: (tab) => HomeShell(key: ValueKey(tab.id)),
        ),
      ),
    );
  }
}

/// The tab bar over the tabs (Z2 D5).
class _TabBar extends ConsumerWidget {
  const _TabBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      DeskTabBar(
        // As ⌘T: the new tab with the picker.
        onNewTab: () => DeskCommands(ref).run(const DeskIntent(DeskCommand.newTab)),
      );
}

/// Pushes [pages] on the navigator of [key] one a frame, so each is laid
/// out before the next covers it (Z2 D6).
Future<void> restorePages(
  GlobalKey<NavigatorState> key,
  List<PageRequest> pages,
  ForwardHistory forward,
) async {
  for (final page in pages) {
    final nav = key.currentState;
    if (nav == null || !nav.mounted) return;
    // Kept pages are not somewhere new: the tab's ⌘] stays (Z2 D8).
    forward.quietly(() => nav.push(deskRouteFor(page, kept: true)));
    await WidgetsBinding.instance.endOfFrame;
  }
}

/// The full window: the rail, and beside it the selected section with the
/// pages it opens (A18 D1).
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  /// Opens a page one section asked for and another feature builds (A23),
  /// on the shown section's navigator: beside the rail, and Back returns to
  /// the section's row.
  void _openRequested(WidgetRef ref, PageRequest request) {
    // Asked for by a ⌘-click or ⌘↩: in a new tab (Z2 D10).
    if (ref.read(newTabArmProvider).divert(request)) return;
    currentSectionNavigator(ref)
        ?.push(deskRouteFor(request))
        .then((_) => request.onClosed?.call());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedSectionProvider);
    // Keep the sections' history from the first switch on (A28 D3).
    ref.watch(sectionHistoryProvider);
    // Settings opens beside the rail too, in the section's area (A18 D1).
    void showSettings() => openSettings(ref);
    // Taken from the container, not the widget's ref: the microtask may
    // run after the shell is gone (A24 D7).
    final container = ProviderScope.containerOf(context, listen: false);
    listenForLostMentions(ref, context);
    ref.listen<PageRequest?>(pageRequestProvider, (_, request) {
      if (request == null) return;
      _openRequested(ref, request);
      // Taken: drop it, so the callback it holds is not kept.
      Future.microtask(
        () => container.read(pageRequestProvider.notifier).state = null,
      );
    });
    Route<void> sectionFirst() => PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      // Any text of the section selects with the mouse, as on the pages it
      // opens (A34 D1).
      pageBuilder: (_, _, _) =>
          DeskSelectionArea(child: _sectionBody(selected, showSettings)),
    );
    // The mouse's back button goes back, as ⌘[ does (A28 D3).
    final arm = ref.read(newTabArmProvider);
    return Listener(
      onPointerDown: (e) {
        if (e.buttons & kBackMouseButton != 0) goBack(ref);
        // And its forward button goes forward, as ⌘] does (Z2 D8).
        if (e.buttons & kForwardMouseButton != 0) goForward(ref);
        // A click with ⌘ held opens the page it opens in a new tab (Z2
        // D10); the click lands on release, so the arm stays until then.
        if (e.buttons & kPrimaryMouseButton != 0) {
          if (HardwareKeyboard.instance.isMetaPressed) {
            arm.arm();
          } else {
            arm.disarm();
          }
        }
      },
      // After the release's tap has run.
      onPointerUp: (_) => scheduleMicrotask(arm.disarm),
      onPointerCancel: (_) => arm.disarm(),
      child: Scaffold(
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
                    // Out of Tab (A29): the rail has ⌘1–⌘8 and the Ctrl
                    // letters, and Tab walking it was the "two calendar
                    // items" of the owner's M11.
                    child: ExcludeFocus(
                      child: NavigationRail(
                        selectedIndex: selected.index,
                        onDestinationSelected: (i) =>
                            selectSection(ref, DeskSection.values[i]),
                        labelType: NavigationRailLabelType.all,
                        // Twelve sections and Settings fill the window's
                        // first height: no mark above them, and labels with
                        // no space of their own around the line.
                        selectedLabelTextStyle: _railLabel(context, true),
                        unselectedLabelTextStyle: _railLabel(context, false),
                        trailing: Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: IconButton(
                                tooltip: 'Ustawienia',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.settings_outlined),
                                onPressed: showSettings,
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
            ),
            const VerticalDivider(width: 1),
            Expanded(
              // A semantics container of its own: a route's modal barrier
              // blocks the semantics of what was painted before it in the same
              // container, which would drop the rail from the accessibility
              // tree (A18 D5).
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                // Its own key per section: a switch drops the pages of the
                // section left and builds the new one fresh.
                // The chat box a page may embed (A28 D7) is the thread of
                // Rozmowy as a box: built here, so the features need not
                // import each other.
                child: ChatPanelHost(
                  build: (spec, {key}) =>
                      ConversationDetailScreen.panel(key: key, panel: spec),
                  // Pliki keeps its Ulubione beside its pages (F10).
                  child: FilesWithFavourites(
                    section: selected,
                    child: Navigator(
                      key: ref.watch(sectionNavigatorKeysProvider)[selected],
                      // The tab knows its pages, to keep them (Z2 D3).
                      observers: [
                        ref.read(sectionPagesProvider).observerOf(selected),
                      ],
                      // A tab kept over a restart opens with its pages,
                      // pushed one a frame after the first: a route built
                      // under another before it was ever laid out breaks
                      // the selection areas of its text.
                      onGenerateInitialRoutes: (_, _) {
                        final pages = ref
                            .read(pendingPagesProvider)
                            .take(selected);
                        if (pages.isNotEmpty) {
                          final key =
                              ref.read(sectionNavigatorKeysProvider)[selected]!;
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => restorePages(
                              key,
                              pages,
                              ref.read(forwardHistoryProvider),
                            ),
                          );
                        }
                        return [sectionFirst()];
                      },
                      onGenerateRoute: (_) => sectionFirst(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  TextStyle? _railLabel(BuildContext context, bool selected) {
    final theme = Theme.of(context);
    return theme.textTheme.labelMedium?.copyWith(
      height: 1,
      color: selected
          ? theme.colorScheme.onSurface
          : theme.colorScheme.onSurfaceVariant,
    );
  }

  Widget _sectionBody(DeskSection section, VoidCallback openSettings) {
    switch (section) {
      case DeskSection.dzis:
        return TodayScreen(onOpenSettings: openSettings);
      case DeskSection.agenda:
        return AgendaScreen(onOpenSettings: openSettings);
      case DeskSection.sprawy:
        return MattersScreen(onOpenSettings: openSettings);
      case DeskSection.zakupy:
        return ShoppingScreen(onOpenSettings: openSettings);
      case DeskSection.rozmowy:
        return ConversationsScreen(onOpenSettings: openSettings);
      case DeskSection.jedzenie:
        return DietScreen(onOpenSettings: openSettings);
      case DeskSection.pinezki:
        return PinsScreen(onOpenSettings: openSettings);
      case DeskSection.miejsca:
        return PlacesScreen(onOpenSettings: openSettings);
      case DeskSection.pliki:
        return FilesScreen(onOpenSettings: openSettings);
      case DeskSection.wykresy:
        return ChartsScreen(onOpenSettings: openSettings);
      case DeskSection.finanse:
        return FinanceScreen(onOpenSettings: openSettings);
      case DeskSection.dziennik:
        return JournalScreen(onOpenSettings: openSettings);
    }
  }
}
