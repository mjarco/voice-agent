import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/app/focus_ring.dart';

/// The mouse selection of the pages beside the rail (A34 D1): any text of a
/// section and of the pages it opens can be selected and copied, as in a
/// bubble of a thread. Each page has its own area, so a drag over the page
/// shown never reaches the text of a page under it.
///
/// A click anywhere in an area gives the area the focus, before the click
/// reaches a row or a button. With nothing selected the window's keys treat
/// that focus as the window's own (↑ ↓, Enter, Space, Tab work after a click
/// as before); with text selected ⌘C copies the text.
class DeskSelection {
  final Map<FocusNode, bool> _areas = {};

  /// Whether [node] is the focus of an area with nothing selected: the
  /// window, for the keys.
  bool idle(FocusNode? node) => _areas[node] == false;

  void _add(FocusNode node) => _areas[node] = false;
  void _remove(FocusNode node) => _areas.remove(node);
  void _changed(FocusNode node, SelectedContent? content) {
    if (_areas.containsKey(node)) {
      _areas[node] = content != null && content.plainText.isNotEmpty;
    }
  }
}

final deskSelectionProvider = Provider<DeskSelection>((ref) => DeskSelection());

/// One page's selection area, known to [DeskSelection].
class DeskSelectionArea extends ConsumerStatefulWidget {
  const DeskSelectionArea({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DeskSelectionArea> createState() => _DeskSelectionAreaState();
}

class _DeskSelectionAreaState extends ConsumerState<DeskSelectionArea> {
  // Out of Tab's way: Tab goes to the page's fields and buttons.
  final _focus = FocusNode(debugLabel: 'page selection', skipTraversal: true);
  late final DeskSelection _selection = ref.read(deskSelectionProvider);

  @override
  void initState() {
    super.initState();
    _selection._add(_focus);
    // A click on a page's text focuses the area; the whole page is no
    // control to frame (seen live on the Mac: a ring round the page).
    excludeFromFocusRing(_focus);
  }

  @override
  void dispose() {
    _selection._remove(_focus);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    focusNode: _focus,
    onSelectionChanged: (content) => _selection._changed(_focus, content),
    child: widget.child,
  );
}

/// The platform's page transitions, with every page in a
/// [DeskSelectionArea] (A34 D1): pages open in the sections from many
/// places, and each is a [MaterialPageRoute], which builds through these.
class DeskPageTransitions extends PageTransitionsBuilder {
  const DeskPageTransitions();

  static const _platform = PageTransitionsTheme();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _platform.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    DeskSelectionArea(child: child),
  );
}

/// The page transitions of the desk's themes.
const deskPageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.macOS: DeskPageTransitions(),
    TargetPlatform.linux: DeskPageTransitions(),
    TargetPlatform.windows: DeskPageTransitions(),
    TargetPlatform.android: DeskPageTransitions(),
    TargetPlatform.iOS: DeskPageTransitions(),
    TargetPlatform.fuchsia: DeskPageTransitions(),
  },
);
