import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a section, a page or a part of one does for the desk's shortcuts
/// (A24): ⌘N, ⌘L, ⌘R, Esc's stop and ⌘⇧C, and the rows of its list (↑ ↓,
/// Enter, Space, ⌘⌫, through [KeyRow]). The window's handler asks the
/// scopes, not the focus: the owner may have clicked anywhere, the rail
/// too, and the section still answers.
///
/// Scopes nest and stack: a command goes to the scope registered last whose
/// page is on top of its navigator and that has a handler for it. So a page
/// pushed over a section answers instead of the section under it, and a
/// field's own scope (Jedzenie's field, the search on Miejsca) adds to its
/// section's.
class ShortcutScope extends ConsumerStatefulWidget {
  const ShortcutScope({
    super.key,
    this.onNew,
    this.onFocusField,
    this.onRefresh,
    this.stopAnswer,
    this.lastAnswer,
    required this.child,
  });

  /// ⌘N: something new in the section.
  final VoidCallback? onNew;

  /// ⌘L: the cursor to the conversation field or the add field.
  final VoidCallback? onFocusField;

  /// ⌘R: read again.
  final VoidCallback? onRefresh;

  /// Esc, first: stops an answer being written; true when there was one.
  final bool Function()? stopAnswer;

  /// ⌘⇧C: the agent's last answer to copy, or null when there is none.
  final String? Function()? lastAnswer;

  final Widget child;

  @override
  ConsumerState<ShortcutScope> createState() => ShortcutScopeState();
}

class ShortcutScopeState extends ConsumerState<ShortcutScope> {
  final KeyListController list = KeyListController();
  late final ShortcutTargets _targets;
  ModalRoute<Object?>? _route;

  /// Whether this scope's page is the one shown: the top of its navigator.
  bool get isShown => mounted && (_route?.isCurrent ?? true);

  ShortcutScope get scope => widget;

  @override
  void initState() {
    super.initState();
    _targets = ref.read(shortcutTargetsProvider);
    _targets._add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _targets._remove(this);
    list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyListScope(controller: list, child: widget.child);
}

/// The scopes alive in the window, oldest first. One per [ProviderScope].
class ShortcutTargets {
  final List<ShortcutScopeState> _scopes = [];

  void _add(ShortcutScopeState s) => _scopes.add(s);
  void _remove(ShortcutScopeState s) => _scopes.remove(s);

  /// The first non-null [pick] over the shown scopes, newest first.
  T? resolve<T>(T? Function(ShortcutScopeState s) pick) {
    for (final s in _scopes.reversed) {
      if (!s.isShown) continue;
      final v = pick(s);
      if (v != null) return v;
    }
    return null;
  }

  /// The list the arrows move in: the newest shown scope with rows.
  KeyListController? get list => resolve((s) => s.list.hasRows ? s.list : null);
}

final shortcutTargetsProvider = Provider<ShortcutTargets>(
  (ref) => ShortcutTargets(),
);

/// The list cursor of one scope (A24): which row ↑ ↓ point at, and what
/// Enter, Space and ⌘⌫ do to it. Rows register while they are built, under
/// their index in the list.
class KeyListController extends ChangeNotifier {
  final Map<int, KeyRowState> _rows = {};
  int? _cursor;
  bool _movedDown = true;

  int? get cursor => _cursor;
  bool get movedDown => _movedDown;
  bool get hasRows => _rows.isNotEmpty;

  /// The row under the cursor, when it is built.
  KeyRowState? get current => _cursor == null ? null : _rows[_cursor];

  void _register(int index, KeyRowState row) => _rows[index] = row;

  void _unregister(int index, KeyRowState row) {
    if (identical(_rows[index], row)) _rows.remove(index);
  }

  /// One row up ([delta] < 0) or down. The first press shows the cursor on
  /// the first row (down) or the last built one (up).
  void move(int delta) {
    if (_rows.isEmpty) return;
    final keys = _rows.keys.toList()..sort();
    final c = _cursor;
    int next;
    if (c == null) {
      next = delta > 0 ? keys.first : keys.last;
    } else if (delta > 0) {
      next = keys.firstWhere((k) => k > c, orElse: () => keys.last);
    } else {
      next = keys.lastWhere((k) => k < c, orElse: () => keys.first);
    }
    _movedDown = delta > 0;
    _cursor = next;
    notifyListeners();
  }
}

/// Gives the rows under it their scope's [KeyListController].
class KeyListScope extends InheritedNotifier<KeyListController> {
  const KeyListScope({
    super.key,
    required KeyListController controller,
    required super.child,
  }) : super(notifier: controller);

  static KeyListController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KeyListScope>()?.notifier;
}

/// One row of a section's list, for the keys (A24): ↑ ↓ put the cursor on
/// it (a ring around it, and it scrolls into view), Enter calls [onOpen],
/// Space [onDone], ⌘⌫ [onDelete]. A null action leaves that key to the rest
/// of the window.
class KeyRow extends StatefulWidget {
  const KeyRow({
    super.key,
    required this.index,
    this.onOpen,
    this.onDone,
    this.onDelete,
    required this.child,
  });

  /// The row's place in its section's list, from 0.
  final int index;
  final VoidCallback? onOpen;
  final VoidCallback? onDone;
  final VoidCallback? onDelete;
  final Widget child;

  @override
  State<KeyRow> createState() => KeyRowState();
}

class KeyRowState extends State<KeyRow> {
  KeyListController? _list;
  bool _wasCurrent = false;

  KeyRow get row => widget;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final list = KeyListScope.maybeOf(context);
    if (!identical(list, _list)) {
      _list?._unregister(widget.index, this);
      _list = list;
    }
    _list?._register(widget.index, this);
  }

  @override
  void didUpdateWidget(KeyRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _list?._unregister(oldWidget.index, this);
      _list?._register(widget.index, this);
    }
  }

  @override
  void dispose() {
    _list?._unregister(widget.index, this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = _list?.cursor == widget.index;
    if (current && !_wasCurrent) {
      final down = _list?.movedDown ?? true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 120),
          alignmentPolicy: down
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      });
    }
    _wasCurrent = current;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: current,
      child: Container(
        foregroundDecoration: current
            ? BoxDecoration(
                border: Border.all(color: scheme.primary, width: 2),
                borderRadius: BorderRadius.circular(10),
              )
            : null,
        child: widget.child,
      ),
    );
  }
}
