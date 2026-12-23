import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The size of the window's text (A28 D2; the owner's "cmd +/- zmiana
/// rozmiaru czcionki"): a factor over the system's size, changed by ⌘+ and
/// ⌘− in steps and put back by ⌘0, kept in the preferences so the next start
/// opens with it.
class TextSizeController extends StateNotifier<double> {
  TextSizeController(this._prefs) : super(normal) {
    _load();
  }

  static const prefsKey = 'desk_text_scale';
  static const normal = 1.0;

  /// The sizes ⌘+ and ⌘− walk through.
  static const steps = [0.8, 0.9, 1.0, 1.1, 1.2, 1.35, 1.5, 1.7, 2.0];

  final Future<SharedPreferences> Function() _prefs;

  /// Whether the owner changed the size before the stored one was read: the
  /// stored one then does not overwrite it.
  bool _touched = false;

  Future<void> _load() async {
    try {
      final stored = (await _prefs()).getDouble(prefsKey);
      if (stored != null && mounted && !_touched) state = _nearest(stored);
    } on Object {
      // No preferences: the normal size.
    }
  }

  static double _nearest(double v) {
    var best = steps.first;
    for (final s in steps) {
      if ((s - v).abs() < (best - v).abs()) best = s;
    }
    return best;
  }

  bool get canGrow => state < steps.last;
  bool get canShrink => state > steps.first;

  /// ⌘+: one step bigger.
  void grow() => _set(steps.firstWhere((s) => s > state, orElse: () => steps.last));

  /// ⌘−: one step smaller.
  void shrink() =>
      _set(steps.lastWhere((s) => s < state, orElse: () => steps.first));

  /// ⌘0: the system's size.
  void reset() => _set(normal);

  void _set(double v) {
    _touched = true;
    if (v == state) return;
    state = v;
    _prefs().then((p) => p.setDouble(prefsKey, v)).catchError((_) => false);
  }
}

final textSizeProvider = StateNotifierProvider<TextSizeController, double>(
  (ref) => TextSizeController(SharedPreferences.getInstance),
);
