import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How the one desk-agent window is presenting itself (A4). A menu-bar app has
/// no second window of its own, so the same window is either the small popover
/// under the tray icon or the full eight-section shell.
enum DeskWindowMode {
  /// A small frameless window under the menu-bar icon: the day's status, a
  /// quick field and the mic.
  popover,

  /// The full window with the navigation rail and the eight sections (A3).
  full,
}

/// The current window mode. The tray presence writes it; the root widget reads
/// it to choose what to draw. Defaults to [DeskWindowMode.full] so the app and
/// its tests behave like A3 until the tray takes over on a desktop.
final windowModeProvider =
    StateProvider<DeskWindowMode>((ref) => DeskWindowMode.full);
