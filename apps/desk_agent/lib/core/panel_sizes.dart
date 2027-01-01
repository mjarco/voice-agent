import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The sizes the owner gave to panels and columns (Z16; the owner's "chciałbym
/// sam móc regulować wysokość tych okienek"), by the panel's name: a height in
/// points, or a column's share of the page's width. What is not there has its
/// default size. Kept on this Mac.
class PanelSizesController extends StateNotifier<Map<String, double>> {
  PanelSizesController(this._prefs) : super(const {}) {
    _load();
  }

  static const prefsKey = 'desk_panel_sizes';

  final Future<SharedPreferences> Function() _prefs;

  /// Changed before what was kept is read: those stay as changed.
  final _touched = <String>{};

  Future<void> _load() async {
    try {
      final raw = (await _prefs()).getString(prefsKey);
      if (raw == null || !mounted) return;
      final kept = {
        for (final MapEntry(:key, :value)
            in (jsonDecode(raw) as Map<String, dynamic>).entries)
          if (value is num && value.isFinite && !_touched.contains(key))
            key: value.toDouble(),
      };
      state = {...kept, ...state};
    } on Object {
      // Nothing kept, or a broken value: the default sizes.
    }
  }

  /// While it is dragged; [keep] stores it at the end.
  void set(String name, double size) {
    _touched.add(name);
    state = {...state, name: size};
  }

  /// Back to the default size.
  void reset(String name) {
    _touched.add(name);
    state = {...state}..remove(name);
    keep();
  }

  void keep() {
    final raw = jsonEncode(state);
    _prefs().then((p) => p.setString(prefsKey, raw)).catchError((_) => false);
  }
}

final panelSizesProvider =
    StateNotifierProvider<PanelSizesController, Map<String, double>>(
      (_) => PanelSizesController(SharedPreferences.getInstance),
    );

/// The edge of a panel, to drag: a strip with a line that shows under the
/// pointer. A double click gives the default size back.
class ResizeHandle extends ConsumerStatefulWidget {
  const ResizeHandle({
    super.key,
    required this.name,
    required this.axis,
    required this.size,
    required this.min,
    required this.max,
    this.scale = 1,
  });

  /// The size's name in [panelSizesProvider].
  final String name;

  /// Which way it is dragged.
  final Axis axis;

  /// The size drawn now, and how far it may go.
  final double size;
  final double min;
  final double max;

  /// The size's change for a point dragged right or down.
  final double scale;

  /// How much room it takes across.
  static const double thickness = 16;

  @override
  ConsumerState<ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends ConsumerState<ResizeHandle> {
  bool _over = false;

  /// The size while it is dragged, past the limits too, so the edge comes
  /// back with the pointer.
  double? _drag;

  void _start() => setState(() => _drag = widget.size);

  void _move(double delta) {
    final to = _drag = (_drag ?? widget.size) + delta * widget.scale;
    ref
        .read(panelSizesProvider.notifier)
        .set(widget.name, to.clamp(widget.min, widget.max));
  }

  void _end() {
    setState(() => _drag = null);
    ref.read(panelSizesProvider.notifier).keep();
  }

  @override
  Widget build(BuildContext context) {
    final across = widget.axis == Axis.horizontal;
    final scheme = Theme.of(context).colorScheme;
    final shown = _over || _drag != null;
    return MouseRegion(
      cursor: across
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Tooltip(
        message: 'Przeciągnij, żeby zmienić rozmiar. Dwuklik: domyślny',
        waitDuration: const Duration(milliseconds: 800),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Two fingers on the trackpad scroll the page, also over an edge.
          supportedDevices: const {
            PointerDeviceKind.mouse,
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
            PointerDeviceKind.invertedStylus,
          },
          onDoubleTap: () =>
              ref.read(panelSizesProvider.notifier).reset(widget.name),
          onHorizontalDragStart: across ? (_) => _start() : null,
          onHorizontalDragUpdate: across ? (d) => _move(d.delta.dx) : null,
          onHorizontalDragEnd: across ? (_) => _end() : null,
          onHorizontalDragCancel: across ? _cancel : null,
          onVerticalDragStart: across ? null : (_) => _start(),
          onVerticalDragUpdate: across ? null : (d) => _move(d.delta.dy),
          onVerticalDragEnd: across ? null : (_) => _end(),
          onVerticalDragCancel: across ? null : _cancel,
          child: SizedBox(
            width: across ? ResizeHandle.thickness : null,
            height: across ? null : ResizeHandle.thickness,
            // A tall column's middle may be out of sight.
            child: Align(
              alignment: across ? const Alignment(0, -1) : Alignment.center,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                margin: across ? const EdgeInsets.only(top: 24) : null,
                width: across ? 4 : 48,
                height: across ? 48 : 4,
                decoration: BoxDecoration(
                  color: shown ? scheme.primary : scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _cancel() {
    if (_drag != null) _end();
  }
}

/// A panel as tall as the owner made it, with the edge to drag under it.
class ResizableHeight extends ConsumerWidget {
  const ResizableHeight({
    super.key,
    required this.name,
    required this.initial,
    this.min = 160,
    this.max = 1600,
    required this.child,
  });

  final String name;

  /// Its height until the owner sets one.
  final double initial;
  final double min;
  final double max;
  final Widget child;

  /// The height drawn for [name].
  static double of(
    WidgetRef ref,
    String name,
    double initial, {
    double min = 160,
    double max = 1600,
  }) => (ref.watch(panelSizesProvider.select((s) => s[name])) ?? initial).clamp(
    min,
    _most(ref, min, max),
  );

  /// No taller than the window lets be seen: a height set on a large screen
  /// would hide the panel's end, and the edge itself, on a small one.
  static double _most(WidgetRef ref, double min, double max) => math.max(
    min,
    math.min(max, MediaQuery.sizeOf(ref.context).height * 0.85),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final height = of(ref, name, initial, min: min, max: max);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: height, child: child),
        ResizeHandle(
          key: Key('resize-$name'),
          name: name,
          axis: Axis.vertical,
          size: height,
          min: min,
          max: _most(ref, min, max),
        ),
      ],
    );
  }
}

/// The left column's share of the width [name], between what each side needs.
double columnShare(
  WidgetRef ref,
  String name, {
  required double initial,
  required double width,
  double least = 320,
}) {
  final (min, max) = columnLimits(width, least);
  return (ref.watch(panelSizesProvider.select((s) => s[name])) ?? initial)
      .clamp(min, max);
}

/// How far the edge between two columns of [width] goes, each [least] wide.
(double, double) columnLimits(double width, double least) {
  final min = (least / width).clamp(0.1, 0.5);
  return (min, 1 - min);
}

/// The edge between two columns whose left one has the [share] of [width].
class ColumnHandle extends StatelessWidget {
  const ColumnHandle({
    super.key,
    required this.name,
    required this.share,
    required this.width,
    this.least = 320,
  });

  final String name;
  final double share;
  final double width;
  final double least;

  @override
  Widget build(BuildContext context) {
    final (min, max) = columnLimits(width, least);
    return ResizeHandle(
      key: Key('resize-$name'),
      name: name,
      axis: Axis.horizontal,
      size: share,
      min: min,
      max: max,
      scale: 1 / width,
    );
  }
}
