import 'dart:io' show Platform, exit;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'package:desk_agent/core/before_quit.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/today/today_providers.dart';
import 'display_pick.dart';
import 'window_mode.dart';

const _popoverSize = Size(380, 480);
const _fullSize = Size(1180, 800);

const _iconIdle = 'assets/tray/tray_idle.png';
const _iconAttention = 'assets/tray/tray_attention.png';

/// The native side tells Dart that the owner asked for the app (A17): it was
/// activated (a launcher, Cmd-Tab, a notification) or reopened (the Dock,
/// `open`) while its window was off screen. See macOS `AppDelegate.swift`.
const _appChannel = MethodChannel('desk_agent/app');

/// Whether the tray presence should run: a real desktop, and not a widget test
/// (the tray/window plugins have no test channel).
bool get _enabled =>
    !Platform.environment.containsKey('FLUTTER_TEST') &&
    (Platform.isMacOS || Platform.isLinux || Platform.isWindows);

/// desk-agent's life in the menu bar (A4): one tray icon that is grey when the
/// day is quiet and orange when it needs the owner (the `attention` state of
/// ADR-API-139), a left click that toggles the popover under it, and a context
/// menu for the full window, a refresh and quit. The whole app shares one
/// window; this controller swaps it between the popover and the full shell
/// through [windowModeProvider] and `window_manager`.
class MenuBarPresence with TrayListener, WindowListener {
  MenuBarPresence(this._ref);

  final Ref _ref;
  bool _started = false;
  String? _iconLevel;
  TodayAttention _latest = const TodayAttention();

  bool get enabled => _enabled;

  Future<void> start() async {
    if (_started || !_enabled) return;
    _started = true;
    trayManager.addListener(this);
    windowManager.addListener(this);
    _appChannel.setMethodCallHandler(_onAppCall);
    await _buildMenu();
    await _apply(_latest);
  }

  /// Keep the icon and tooltip in step with the day. Fed from a `ref.listen`
  /// on [todayProvider]; a day that is still loading or errored stays quiet.
  void onToday(AsyncValue<TodayView> day) {
    _latest = day.asData?.value.attention ?? const TodayAttention();
    if (_started) _apply(_latest);
  }

  Future<void> _apply(TodayAttention a) async {
    final level = a.isOrange ? 'attention' : 'idle';
    if (level != _iconLevel) {
      _iconLevel = level;
      // The grey icon is a template so macOS tints it for the light/dark menu
      // bar; the orange one keeps its colour.
      await trayManager.setIcon(
        a.isOrange ? _iconAttention : _iconIdle,
        isTemplate: !a.isOrange,
      );
    }
    await trayManager.setToolTip(a.line.isEmpty ? 'desk-agent' : a.line);
  }

  Future<void> _buildMenu() async {
    await trayManager.setContextMenu(
      Menu(
        items: [
          MenuItem(key: 'full', label: 'Otwórz pełny widok'),
          MenuItem(key: 'refresh', label: 'Odśwież'),
          MenuItem.separator(),
          MenuItem(key: 'quit', label: 'Zakończ'),
        ],
      ),
    );
  }

  // Left click toggles the popover; right click opens the context menu.
  @override
  void onTrayIconMouseDown() => _togglePopover();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'full':
        openFull();
      case 'refresh':
        _ref.invalidate(todayProvider);
      case 'quit':
        // The app no longer quits when its window closes (AppDelegate), so quit
        // the process directly, the tabs written first (Z2 D9).
        _ref
            .read(deskTabsProvider)
            .keepNow()
            .whenComplete(_ref.read(beforeQuitProvider).run)
            .whenComplete(() => exit(0));
    }
  }

  /// Activating the app shows the full window, unless a window is already on
  /// screen (the popover a click on the icon has just opened stays).
  Future<void> _onAppCall(MethodCall call) async {
    if (call.method != 'activated') return;
    if (await windowManager.isVisible()) return;
    await openFull();
  }

  Future<void> _togglePopover() async {
    final visible = await windowManager.isVisible();
    if (visible && _ref.read(windowModeProvider) == DeskWindowMode.popover) {
      await windowManager.hide();
      return;
    }
    await showPopover();
  }

  /// Show the small window under the tray icon, on the display that was
  /// clicked (A8): each display has its own menu bar with the icon.
  Future<void> showPopover() async {
    _ref.read(windowModeProvider.notifier).state = DeskWindowMode.popover;
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    await windowManager.setResizable(false);
    await windowManager.setSize(_popoverSize);
    final place = await _clickedDisplay();
    if (place != null) {
      await windowManager.setPosition(
          popoverOrigin(place.display, place.anchor.dx, _popoverSize));
    }
    await windowManager.setAlwaysOnTop(true);
    await windowManager.show();
    await windowManager.focus();
  }

  /// Switch the same window to the full eight-section shell, centred on the
  /// display the owner is working on (where the popover or the menu was).
  Future<void> openFull() async {
    _ref.read(windowModeProvider.notifier).state = DeskWindowMode.full;
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setResizable(true);
    final place = await _clickedDisplay();
    if (place != null) {
      await windowManager.setBounds(centeredOn(place.display, _fullSize));
    } else {
      await windowManager.setSize(_fullSize);
      await windowManager.center();
    }
    await windowManager.show();
    await windowManager.focus();
  }

  /// The display under the cursor (the click on the icon, the popover's
  /// button and the menu item all happen there), falling back to the tray
  /// icon's own bounds. Null when neither can be read: the window then stays
  /// where it is.
  Future<({Rect display, Offset anchor})?> _clickedDisplay() async {
    try {
      final displays = [
        for (final d in await screenRetriever.getAllDisplays())
          (d.visiblePosition ?? Offset.zero) & (d.visibleSize ?? d.size),
      ];
      Offset? anchor;
      try {
        anchor = await screenRetriever.getCursorScreenPoint();
      } catch (_) {}
      anchor ??= (await trayManager.getBounds())?.center;
      if (anchor == null) return null;
      final display = displayFor(displays, anchor);
      return display == null ? null : (display: display, anchor: anchor);
    } catch (_) {
      // Best effort: if the displays can't be read, leave the window be.
      return null;
    }
  }

  // A popover that loses focus hides itself, like a native menu-bar window.
  @override
  void onWindowBlur() {
    if (_started && _ref.read(windowModeProvider) == DeskWindowMode.popover) {
      windowManager.hide();
    }
  }

  void dispose() {
    if (!_started) return;
    trayManager.removeListener(this);
    windowManager.removeListener(this);
    _appChannel.setMethodCallHandler(null);
  }
}

/// Creates the tray presence and keeps its icon in step with the day. Watched
/// once at the root. A no-op off a desktop and under tests.
final menuBarPresenceProvider = Provider<MenuBarPresence>((ref) {
  final presence = MenuBarPresence(ref);
  if (presence.enabled) {
    ref.onDispose(presence.dispose);
    ref.listen<AsyncValue<TodayView>>(
      todayProvider,
      (_, next) => presence.onToday(next),
      fireImmediately: true,
    );
    presence.start();
  }
  return presence;
});
