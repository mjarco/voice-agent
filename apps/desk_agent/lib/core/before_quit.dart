import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What still has to be written down when the app quits: ⌘Q and the tray's
/// Zakończ run these after the tabs are kept.
class BeforeQuit {
  final _tasks = <Future<void> Function()>{};

  void add(Future<void> Function() task) => _tasks.add(task);
  void remove(Future<void> Function() task) => _tasks.remove(task);

  /// Runs them all; one that fails or hangs does not hold the quit.
  Future<void> run() => Future.wait([
    for (final task in _tasks.toList())
      task().timeout(const Duration(seconds: 2)).catchError((_) {}),
  ]);
}

final beforeQuitProvider = Provider<BeforeQuit>((_) => BeforeQuit());
