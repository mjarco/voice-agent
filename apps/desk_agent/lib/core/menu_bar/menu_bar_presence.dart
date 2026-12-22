import 'dart:io' show Platform, exit;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'package:desk_agent/features/today/today_providers.dart';
import 'window_mode.dart';

const _popoverSize = Size(380, 480);
const _fullSize = Size(1180, 760);

const _iconIdle = 'assets/tray/tray_idle.png';
const _iconAttention = 'assets/tray/tray_attention.png';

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
        // the process directly.
        exit(0);
    }
  }

  Future<void> _togglePopover() async {
    final visible = await windowManager.isVisible();
    if (visible && _ref.read(windowModeProvider) == DeskWindowMode.popover) {
      await windowManager.hide();
      return;
    }
    await showPopover();
  }

  /// Show the small window under the tray icon.
  Future<void> showPopover() async {
    _ref.read(windowModeProvider.notifier).state = DeskWindowMode.popover;
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    await windowManager.setResizable(false);
    await windowManager.setSize(_popoverSize);
    await _positionTopRight(_popoverSize);
    await windowManager.setAlwaysOnTop(true);
    await windowManager.show();
    await windowManager.focus();
  }

  /// Switch the same window to the full eight-section shell.
  Future<void> openFull() async {
    _ref.read(windowModeProvider.notifier).state = DeskWindowMode.full;
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setResizable(true);
    await windowManager.setSize(_fullSize);
    await windowManager.center();
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> _positionTopRight(Size size) async {
    try {
      final display = await screenRetriever.getPrimaryDisplay();
      final pos = display.visiblePosition ?? Offset.zero;
      final vis = display.visibleSize ?? display.size;
      final x = pos.dx + vis.width - size.width - 8;
      final y = pos.dy + 8;
      await windowManager.setPosition(Offset(x, y));
    } catch (_) {
      // Best effort: if the display can't be read, leave the window where it is.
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
