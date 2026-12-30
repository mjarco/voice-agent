import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The window's messages (Z7 D3; the owner's "z prawej strony i dyskretne,
/// jedna linia 12pt takiej szerokości jak napis z guzikami i 5px marginu"):
/// every `showSnackBar` of the app comes through here and is drawn as one
/// short line in the bottom right corner. The callers stay as they were.
class DeskMessenger extends ScaffoldMessenger {
  const DeskMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => DeskMessengerState();
}

class DeskMessengerState extends ScaffoldMessengerState {
  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) => super.showSnackBar(
    _discreet(snackBar, AboveMessages._lift(context)),
    snackBarAnimationStyle: snackBarAnimationStyle,
  );
}

/// The gap between a message and the window's edges.
const deskMessageGap = 5.0;

SnackBar _discreet(SnackBar bar, double lift) {
  // Not a GlobalKey: every tab has its own Scaffold, and the message is
  // built in each of them, the hidden ones too.
  final lines = <State>{};
  return SnackBar(
    key: bar.key,
    behavior: SnackBarBehavior.floating,
    margin: EdgeInsets.fromLTRB(
      deskMessageGap,
      0,
      deskMessageGap,
      deskMessageGap + lift,
    ),
    padding: EdgeInsets.zero,
    elevation: 2,
    // The bar spans the window; what shows, and what takes a click, is only
    // the line at its right end.
    shape: _LineShape(lines),
    hitTestBehavior: HitTestBehavior.deferToChild,
    duration: bar.duration,
    persist: bar.persist,
    onVisible: bar.onVisible,
    dismissDirection: bar.dismissDirection,
    // Its own, small ones are in the line.
    showCloseIcon: false,
    content: Align(
      alignment: Alignment.centerRight,
      heightFactor: 1,
      child: _MessageLine(
        lines: lines,
        content: bar.content,
        action: bar.action,
      ),
    ),
  );
}

class _MessageLine extends StatefulWidget {
  const _MessageLine({required this.lines, required this.content, this.action});

  /// Where the line is built, for the bar's shape.
  final Set<State> lines;
  final Widget content;
  final SnackBarAction? action;

  @override
  State<_MessageLine> createState() => _MessageLineState();
}

class _MessageLineState extends State<_MessageLine> {
  Widget get content => widget.content;
  SnackBarAction? get action => widget.action;

  @override
  void initState() {
    super.initState();
    widget.lines.add(this);
  }

  @override
  void dispose() {
    widget.lines.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 12,
      height: 1.3,
      color: scheme.onInverseSurface,
    );
    final text = content is Text ? (content as Text).data : null;
    // A long message is cut to the window and shown whole under the mouse.
    final line = DefaultTextStyle(
      style: style,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      child: text == null ? content : Text(text.replaceAll('\n', ' ')),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 2, action == null ? 2 : 0, 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: text == null ? line : Tooltip(message: text, child: line),
          ),
          if (action case final a?)
            TextButtonTheme(
              data: TextButtonThemeData(
                style: TextButton.styleFrom(
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 24),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                ),
              ),
              child: a,
            ),
          IconButton(
            key: const Key('message-close'),
            tooltip: 'Zamknij (Esc)',
            icon: const Icon(Icons.close),
            iconSize: 14,
            color: scheme.onInverseSurface,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 24, height: 24),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
            ),
            onPressed: () => ScaffoldMessenger.of(
              context,
            ).hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss),
          ),
        ],
      ),
    );
  }
}

/// The right end of the bar, as wide as its line: Material paints and takes
/// clicks only there. All of [lines] are the same message in windows of one
/// size, so of one width.
class _LineShape extends ShapeBorder {
  const _LineShape(this.lines);

  final Set<State> lines;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    var width = 0.0;
    for (final l in lines) {
      final box = l.mounted ? l.context.findRenderObject() : null;
      if (box is RenderBox && box.hasSize) {
        width = math.max(width, box.size.width);
      }
    }
    return Path()..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          math.max(rect.left, rect.right - width),
          rect.top,
          rect.right,
          rect.bottom,
        ),
        const Radius.circular(6),
      ),
    );
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;
}

/// Something at the window's bottom a message must not cover: a
/// conversation's field with its send button (Z7 D3). A message shown while
/// it is there stands above it.
class AboveMessages extends StatefulWidget {
  const AboveMessages({super.key, required this.child});

  final Widget child;

  static final Set<_AboveMessagesState> _shown = {};

  /// How much higher a message shown now has to stand.
  static double _lift(BuildContext messenger) {
    final window = messenger.findRenderObject();
    if (window is! RenderBox || !window.hasSize) return 0;
    final bottom = window.size.height;
    var lift = 0.0;
    for (final s in _shown) {
      final box = s.context.findRenderObject();
      // A page under another one, or a tab not shown, has its tickers off.
      if (box is! RenderBox ||
          !box.hasSize ||
          !box.attached ||
          !s._ticking ||
          !(s._route?.isCurrent ?? true)) {
        continue;
      }
      final top = box.localToGlobal(Offset.zero, ancestor: window).dy;
      // Only one that reaches where a message would be.
      if (top < bottom && top + box.size.height > bottom - _messageHeight) {
        lift = math.max(lift, bottom - top);
      }
    }
    return lift;
  }

  static const _messageHeight = 36.0;

  @override
  State<AboveMessages> createState() => _AboveMessagesState();
}

class _AboveMessagesState extends State<AboveMessages> {
  var _ticking = true;
  ModalRoute<Object?>? _route;

  @override
  void initState() {
    super.initState();
    AboveMessages._shown.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ticking = TickerMode.valuesOf(context).enabled;
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    AboveMessages._shown.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
