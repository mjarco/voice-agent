import 'package:flutter/material.dart';

/// What ⌘L, ⌘↩ and the rest find on the page shown (A29): its text fields,
/// its form's save, its top route. No page wires them one by one.

/// The route on top of [navigator]: the page shown, or a dialog over it.
Route<Object?>? topRoute(NavigatorState? navigator) {
  if (navigator == null) return null;
  Route<Object?>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// The text fields of [route] that can take the cursor, in reading order
/// (top to bottom, then left to right).
List<FocusNode> textFieldsOf(Route<Object?>? route) {
  final root = route is ModalRoute<Object?> ? route.subtreeContext : null;
  if (root == null || !root.mounted) return const [];
  final nodes = <FocusNode>[];
  void visit(Element e) {
    final w = e.widget;
    if (w is EditableText) {
      final n = w.focusNode;
      if (!w.readOnly && n.canRequestFocus && n.context != null) nodes.add(n);
      return;
    }
    // Hidden parts hold no field to go to.
    if (w is Offstage && w.offstage) return;
    if (w is Visibility && !w.visible) return;
    e.visitChildren(visit);
  }

  root.visitChildElements(visit);
  return sortedByReading(nodes);
}

/// [nodes] in reading order: top to bottom, and left to right on one line.
List<FocusNode> sortedByReading(List<FocusNode> nodes) {
  final sorted = [...nodes];
  sorted.sort((a, b) {
    final ra = a.rect, rb = b.rect;
    final dy = (ra.top - rb.top).round();
    if (dy.abs() > 4) return dy;
    return ra.left.compareTo(rb.left);
  });
  return sorted;
}

/// ⌘L over [fields]: the field after the one with the cursor, round and
/// round; the first one when the cursor is in none. True when a field took
/// the cursor.
bool focusNextField(List<FocusNode> fields) {
  if (fields.isEmpty) return false;
  final at = fields.indexWhere((n) => n.hasFocus);
  fields[(at + 1) % fields.length].requestFocus();
  return true;
}

/// ⌘↩: save the form or the dialog the cursor is in (A29). A form page gives
/// its save with [SubmitScope]; a dialog without one saves with its last
/// enabled [FilledButton] (an [AlertDialog]'s action).
class SubmitIntent extends Intent {
  const SubmitIntent();
}

/// Gives the page or the dialog under it a save for ⌘↩.
class SubmitScope extends StatelessWidget {
  const SubmitScope({super.key, required this.onSubmit, required this.child});

  /// Null while the form cannot be saved (a write on its way).
  final VoidCallback? onSubmit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: {SubmitIntent: _SubmitAction(onSubmit)},
      child: child,
    );
  }
}

class _SubmitAction extends Action<SubmitIntent> {
  _SubmitAction(this._onSubmit);

  final VoidCallback? _onSubmit;

  @override
  bool isEnabled(SubmitIntent intent) => _onSubmit != null;

  @override
  Object? invoke(SubmitIntent intent) {
    _onSubmit?.call();
    return null;
  }
}

/// The save of the form around the focus, when it has one.
VoidCallback? formSubmitAt(BuildContext? focus) {
  if (focus == null || !focus.mounted) return null;
  final action = Actions.maybeFind<SubmitIntent>(
    focus,
    intent: const SubmitIntent(),
  );
  if (action == null || !action.isEnabled(const SubmitIntent())) return null;
  return () => Actions.invoke(focus, const SubmitIntent());
}

/// The last enabled [FilledButton] of [route]: a dialog's default action.
VoidCallback? defaultButtonOf(Route<Object?>? route) {
  final root = route is ModalRoute<Object?> ? route.subtreeContext : null;
  if (root == null || !root.mounted) return null;
  VoidCallback? last;
  void visit(Element e) {
    final w = e.widget;
    if (w is FilledButton && w.onPressed != null) last = w.onPressed;
    e.visitChildren(visit);
  }

  root.visitChildElements(visit);
  return last;
}
