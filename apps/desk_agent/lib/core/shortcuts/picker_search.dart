import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';

/// The search field of a picker (A29): the owner types, ↓ goes from the
/// field to the results, Enter picks the first result.
///
/// In a dialog the results are buttons and list tiles: ↓ moves the focus to
/// the first of them, and from there ↑ ↓ walk them (Flutter's directional
/// focus, which scrolls them into view; the focus ring shows where it is)
/// and Enter picks one; ↑ from the first goes back to the field. On a page
/// whose results are rows of the list keys ([KeyRow]), ↓ leaves the field
/// and puts the list cursor on the first row instead.
class PickerSearch extends StatelessWidget {
  const PickerSearch({super.key, required this.child, this.onEnter});

  /// The field.
  final Widget child;

  /// Enter in the field: picks the first result. Null leaves Enter to the
  /// field.
  final VoidCallback? onEnter;

  void _down(BuildContext context) {
    final list = KeyListScope.maybeOf(context);
    if (list != null && list.hasRows) {
      FocusManager.instance.primaryFocus?.unfocus();
      list.move(1);
      return;
    }
    FocusManager.instance.primaryFocus?.nextFocus();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _down(context),
        const SingleActivator(LogicalKeyboardKey.enter): ?onEnter,
      },
      child: child,
    );
  }
}
