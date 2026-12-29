import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/before_quit.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';

/// The shown tab's providers over the whole window (ADR-ARCH-021 §2): set
/// above the app's root navigator, so the window's keys, the menu bar, the
/// popover and every dialog read and change the tab shown, never knowing
/// that there are tabs.
class ActiveTabScope extends ConsumerWidget {
  const ActiveTabScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(deskTabsProvider);
    return UncontrolledProviderScope(
      container: tabs.active.container,
      child: child,
    );
  }
}

/// The tabs of the full window, each the whole view with the rail
/// ([shell]), and the tab bar above them ([bar]). A tab is built the first
/// time it is shown and then kept, hidden, with its tickers stopped and out
/// of the focus (ADR-ARCH-021 §3): an answer being written in it goes on.
class TabbedShell extends ConsumerStatefulWidget {
  const TabbedShell({super.key, required this.shell, this.bar});

  /// The view of one tab, built inside its provider scope.
  final Widget Function(DeskTab tab) shell;

  /// The tab bar; null draws none.
  final Widget? bar;

  @override
  ConsumerState<TabbedShell> createState() => _TabbedShellState();
}

class _TabbedShellState extends ConsumerState<TabbedShell> {
  String? _shown;

  /// ⌘Q and the app menu's Zakończ write the tabs down before the app goes,
  /// as the tray's Zakończ does (review of Z2, finding 5).
  late final _exit = AppLifecycleListener(
    onExitRequested: () async {
      final quit = ref.read(beforeQuitProvider);
      await ref.read(deskTabsProvider).keepNow();
      await quit.run();
      return AppExitResponse.exit;
    },
  );

  @override
  void initState() {
    super.initState();
    _exit;
  }

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = ref.watch(deskTabsProvider);
    final active = tabs.active;
    if (_shown != active.id) {
      final first = _shown == null;
      _shown = active.id;
      // The tab shown takes the focus back where it left it; at the start
      // the window's own node keeps it.
      if (!first) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && active.focus.context != null) {
            active.focus.requestFocus();
          }
        });
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?widget.bar,
        Expanded(
          child: Stack(
            children: [
              for (final tab in tabs.tabs)
                if (tab.built)
                  Positioned.fill(
                    key: ValueKey(tab.id),
                    child: _TabHost(
                      tab: tab,
                      shown: identical(tab, active),
                      child: widget.shell(tab),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TabHost extends StatelessWidget {
  const _TabHost({required this.tab, required this.shown, required this.child});

  final DeskTab tab;
  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return UncontrolledProviderScope(
      container: tab.container,
      child: Offstage(
        offstage: !shown,
        child: TickerMode(
          enabled: shown,
          child: ExcludeFocus(
            excluding: !shown,
            child: FocusScope(node: tab.focus, child: child),
          ),
        ),
      ),
    );
  }
}
