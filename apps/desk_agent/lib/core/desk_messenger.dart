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
    DeskSnackBar.of(snackBar),
    snackBarAnimationStyle: snackBarAnimationStyle,
  );
}

/// The gap between a message and the window's edges.
const deskMessageGap = 5.0;

/// A message as the desk draws it: a line of its own instead of Material's
/// bar, which spans the window and takes the clicks beside its text. The
/// queue, the time and "Cofnij" are still the messenger's.
class DeskSnackBar extends SnackBar {
  const DeskSnackBar._({
    super.key,
    required super.content,
    super.action,
    required super.duration,
    super.persist,
    super.onVisible,
    super.animation,
  }) : super(behavior: SnackBarBehavior.floating);

  factory DeskSnackBar.of(
    SnackBar bar, {
    Key? key,
    Animation<double>? animation,
  }) => DeskSnackBar._(
    key: bar.key ?? key,
    content: bar.content,
    action: bar.action,
    duration: bar.duration,
    persist: bar.persist,
    onVisible: bar.onVisible,
    animation: animation ?? bar.animation,
  );

  @override
  SnackBar withAnimation(Animation<double> newAnimation, {Key? fallbackKey}) =>
      DeskSnackBar.of(this, key: fallbackKey, animation: newAnimation);

  @override
  State<SnackBar> createState() => _DeskSnackBarState();
}

class _DeskSnackBarState extends State<SnackBar> {
  /// How much higher the line stands now, over a conversation's field.
  var _lift = 0.0;
  var _seen = false;

  @override
  void initState() {
    super.initState();
    widget.animation!.addStatusListener(_onStatus);
    _follow();
  }

  @override
  void didUpdateWidget(SnackBar old) {
    super.didUpdateWidget(old);
    if (old.animation == widget.animation) return;
    old.animation!.removeStatusListener(_onStatus);
    widget.animation!.addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    widget.animation!.removeStatusListener(_onStatus);
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _seen) return;
    _seen = true;
    widget.onVisible?.call();
  }

  /// After each frame while the message lives: another page, another tab or
  /// a field grown by a line moves it. It asks for no frame by itself.
  void _follow() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final lift = AboveMessages._lift(ScaffoldMessenger.of(context).context);
    if (lift != _lift) setState(() => _lift = lift);
    _follow();
  });

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: widget.animation!,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        deskMessageGap,
        0,
        deskMessageGap,
        deskMessageGap + _lift,
      ),
      child: Align(
        alignment: Alignment.centerRight,
        heightFactor: 1,
        child: Semantics(
          container: true,
          liveRegion: true,
          onDismiss: () => ScaffoldMessenger.of(
            context,
          ).removeCurrentSnackBar(reason: SnackBarClosedReason.dismiss),
          child: Material(
            color: Theme.of(context).colorScheme.inverseSurface,
            elevation: 2,
            borderRadius: BorderRadius.circular(6),
            child: _MessageLine(content: widget.content, action: widget.action),
          ),
        ),
      ),
    ),
  );
}

class _MessageLine extends StatelessWidget {
  const _MessageLine({required this.content, this.action});

  final Widget content;
  final SnackBarAction? action;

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
            child: text == null
                ? line
                : Tooltip(
                    message: text,
                    excludeFromSemantics: true,
                    child: line,
                  ),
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

/// Something at the window's bottom a message must not cover: a
/// conversation's field with its send button (Z7 D3). A message stands above
/// it for as long as it is there.
class AboveMessages extends StatefulWidget {
  const AboveMessages({super.key, required this.child});

  final Widget child;

  static final Set<_AboveMessagesState> _shown = {};

  /// How much higher a message has to stand now.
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
