import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Focus nodes the ring never frames: the window's own node, a list that
/// scrolls by keys (A29).
final Expando<bool> _noRing = Expando('no focus ring');

/// Keeps the ring off [node].
void excludeFromFocusRing(FocusNode node) => _noRing[node] = true;

/// The ring around what has the keyboard focus (A29): 2 px in the accent
/// colour, as the list cursor's ring, over every button, link, chip and
/// switch. Material's own mark of a focused button is a faint overlay that
/// the owner could not see ("nie widzę żadnego elementu podświetlonego").
///
/// One ring for the whole window, dialogs too, drawn above everything. Only
/// while the keyboard is in use (the focus highlight mode is traditional),
/// and not around a text field, which marks its own focus with its border.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  Rect? _rect;
  bool _alive = true;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_check);
    FocusManager.instance.addHighlightModeListener(_modeChanged);
    // After every frame's layout: the focused widget may have moved (a
    // scroll, a page pushed) without the focus changing.
    SchedulerBinding.instance.addPersistentFrameCallback(_frame);
  }

  @override
  void dispose() {
    _alive = false;
    FocusManager.instance.removeListener(_check);
    FocusManager.instance.removeHighlightModeListener(_modeChanged);
    super.dispose();
  }

  void _modeChanged(FocusHighlightMode _) => _check();

  void _frame(Duration _) {
    if (!_alive) return;
    final rect = _target();
    if (rect == _rect) return;
    // Not during the frame: the next one draws the ring where it now is.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_alive && mounted) _check();
    });
  }

  void _check() {
    if (!mounted) return;
    final rect = _target();
    if (rect != _rect) setState(() => _rect = rect);
  }

  /// Where the ring goes, in the window's coordinates; null for no ring.
  Rect? _target() {
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return null;
    }
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode || _noRing[node] == true) {
      return null;
    }
    final context = node.context;
    if (context == null || !context.mounted) return null;
    if (context.widget is EditableText ||
        context.findAncestorWidgetOfExactType<EditableText>() != null) {
      return null;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final own = this.context.findRenderObject();
    if (own is! RenderBox || !own.attached) return null;
    final origin = box.localToGlobal(Offset.zero, ancestor: own);
    final rect = origin & box.size;
    if (rect.isEmpty) return null;
    return rect;
  }

  @override
  Widget build(BuildContext context) {
    final rect = _rect;
    final color = Theme.of(context).colorScheme.primary;
    return Stack(
      children: [
        widget.child,
        if (rect != null)
          Positioned.fromRect(
            rect: rect.inflate(2),
            child: IgnorePointer(
              child: DecoratedBox(
                key: const Key('focus-ring'),
                decoration: BoxDecoration(
                  border: Border.all(color: color, width: 2),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
