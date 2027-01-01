import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    this.onNewOther,
    this.newOtherLabel,
    this.onEdit,
    this.onSave,
    this.onFocusField,
    this.onRefresh,
    this.onStep,
    this.onFavourite,
    this.favouriteLabel,
    this.onSide,
    this.onLink,
    this.stopAnswer,
    this.lastAnswer,
    this.newLabel,
    this.tabEntersList = true,
    this.listFromEnd = false,
    this.leaveList,
    required this.child,
  });

  /// Whether the cursor enters the list at its last row (A33): a
  /// conversation, read from the newest message up. Otherwise ↓ and Tab
  /// enter at the first row, ↑ at the last.
  final bool listFromEnd;

  /// Where the cursor goes when it leaves the list (A33): ↓ past the last
  /// row and Esc on a row call it, with the cursor taken off the list. A
  /// conversation goes back to its field.
  final VoidCallback? leaveList;

  /// What ⌘N makes here, for the "Tutaj" group of ⌘/ (A29): "Nowa
  /// rutyna", "Dodaj posiłek"…
  final String? newLabel;

  /// Whether Tab with no row under the cursor puts the cursor on the first
  /// row (A29). Off on a matter's page, where Tab goes to its chat box first
  /// (A28 D7).
  final bool tabEntersList;

  /// ⌘N: something new in the section.
  final VoidCallback? onNew;

  /// ⌘⇧N: the second kind of new thing here, and its name for ⌘/ and ⌘K.
  final VoidCallback? onNewOther;
  final String? newOtherLabel;

  /// E with no row under the cursor (Z7 D1): edit what the page shows.
  final VoidCallback? onEdit;

  /// ⌘S (Z8 D3): save what is unsaved here; null with nothing to save.
  final VoidCallback? onSave;

  /// ⌘L: the cursor to the conversation field or the add field.
  final VoidCallback? onFocusField;

  /// ⌘R: read again.
  final VoidCallback? onRefresh;

  /// ← (-1) and → (1): the day or the week before and after (Z4).
  final void Function(int delta)? onStep;

  /// ⌘D: the path shown into Ulubione or out of it (F10).
  final VoidCallback? onFavourite;

  /// What ⌘D does here now, for ⌘/ and ⌘K: "Dodaj do ulubionych" or
  /// "Usuń z ulubionych".
  final String? favouriteLabel;

  /// ⌘\: the panel beside the text, shown or hidden (Z14).
  final VoidCallback? onSide;

  /// ⇧⌘K: a link to another file into the text (Z16).
  final VoidCallback? onLink;

  /// Esc, first: stops an answer being written; true when there was one.
  final bool Function()? stopAnswer;

  /// ⌘⇧C: the agent's last answer to copy, or null when there is none.
  final String? Function()? lastAnswer;

  final Widget child;

  @override
  ConsumerState<ShortcutScope> createState() => ShortcutScopeState();
}

class ShortcutScopeState extends ConsumerState<ShortcutScope>
    implements NotDoneHost {
  @override
  VoidCallback? askNotDone;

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
  Widget build(BuildContext context) {
    list
      ..fromEnd = widget.listFromEnd
      ..onPastEnd = widget.leaveList;
    return KeyListScope(controller: list, child: widget.child);
  }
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
  KeyListController? get list => listScope?.list;

  /// The newest shown scope with rows.
  ShortcutScopeState? get listScope =>
      resolve((s) => s.list.hasRows ? s : null);
}

final shortcutTargetsProvider = Provider<ShortcutTargets>(
  (ref) => ShortcutTargets(),
);

/// The list cursor of one scope (A24): which row ↑ ↓ point at, and what
/// Enter, Space and ⌘⌫ do to it. Rows register while they are built, under
/// their index in the list and the id of what they show.
///
/// The cursor follows the row's id, not its place (A24 D6): when Space or
/// ⌘⌫ takes the row out of the list, the cursor points at nothing, so a
/// second press cannot act on the row that moved up into its place. The
/// next ↑ ↓ go on from where it was. While a Space or ⌘⌫ write is on its
/// way, [busy] refuses the next one.
class KeyListController extends ChangeNotifier {
  final Map<int, KeyRowState> _rows = {};
  String? _cursorId;
  int? _cursorIndex;
  bool _movedDown = true;

  /// The cursor enters at the last row (A33, [ShortcutScope.listFromEnd]).
  bool fromEnd = false;

  /// ↓ past the last row (A33, [ShortcutScope.leaveList]).
  VoidCallback? onPastEnd;

  /// Takes the cursor off the list, as [ShortcutScope.leaveList] does.
  void leave() {
    clearCursor();
    onPastEnd?.call();
  }

  /// Takes the cursor off the list, going nowhere: the place it was is
  /// forgotten, so the next ↑ ↓ enter the list again (A33).
  void clearCursor() {
    if (_cursorId == null && _cursorIndex == null) return;
    _cursorId = null;
    _cursorIndex = null;
    notifyListeners();
  }

  /// Puts the cursor on the row [id], built now or later (A34 D3: a matter
  /// opened with one of its tasks chosen); the row scrolls into view as it
  /// does under the arrows.
  void select(String id) {
    _cursorId = id;
    // Its place, once built: when the row leaves the list, ↓ goes on there.
    _cursorIndex = _rows.values
        .where((r) => r.row.id == id)
        .firstOrNull
        ?.row
        .index;
    _movedDown = true;
    notifyListeners();
  }

  bool _busy = false;

  /// The id of the row under the cursor.
  String? get cursorId => _cursorId;
  bool get movedDown => _movedDown;
  bool get hasRows => _rows.isNotEmpty;

  /// A Space or ⌘⌫ write is on its way.
  bool get busy => _busy;

  /// The row under the cursor, when it is built.
  KeyRowState? get current {
    final id = _cursorId;
    if (id == null) return null;
    // The row where the cursor was put, while it is still that row: two
    // rows with one id (two meetings PA gives no key) must not both count
    // as under the cursor, nor send ↓ back to the first of them.
    final there = _rows[_cursorIndex];
    if (there != null && there.row.id == id) return there;
    // Else the row moved (a list read again): found by its id.
    for (final r in _rows.values) {
      if (r.row.id == id) return r;
    }
    return null;
  }

  void _register(int index, KeyRowState row) => _rows[index] = row;

  void _unregister(int index, KeyRowState row) {
    if (identical(_rows[index], row)) _rows.remove(index);
  }

  /// One row up ([delta] < 0) or down. The first press shows the cursor on
  /// the first row (down) or the last built one (up). When the row under
  /// the cursor has left the list, ↓ goes to the row now in its place and ↑
  /// to the one above it.
  ///
  /// A row taller than the view (a long answer) is read first (A33): ↓
  /// scrolls down through it until its end shows, ↑ up until its top does,
  /// and only then the cursor goes on.
  void move(int delta) {
    if (_rows.isEmpty) return;
    final keys = _rows.keys.toList()..sort();
    final shown = current;
    if (shown != null && shown.scrollWithin(delta)) return;
    final at = shown?.row.index ?? _cursorIndex;
    if (delta > 0 && shown != null && at == keys.last && onPastEnd != null) {
      leave();
      return;
    }
    int next;
    if (at == null) {
      next = delta > 0 && !fromEnd ? keys.first : keys.last;
    } else if (delta > 0) {
      next = shown == null
          ? keys.firstWhere((k) => k >= at, orElse: () => keys.last)
          : keys.firstWhere((k) => k > at, orElse: () => keys.last);
    } else {
      next = keys.lastWhere((k) => k < at, orElse: () => keys.first);
    }
    _movedDown = delta > 0;
    _cursorIndex = next;
    _cursorId = _rows[next]!.row.id;
    notifyListeners();
  }

  /// Runs a Space or ⌘⌫ write of the row under the cursor, one at a time.
  Future<void> act(Future<void> Function()? write) async {
    if (write == null || _busy) return;
    _busy = true;
    try {
      await write();
    } finally {
      _busy = false;
    }
  }
}

/// The window's own focus node, where the list keys work: a page whose row was
/// clicked gives the focus there, so Enter and Space are the row's and not
/// those of a button left focused (Z9 D4).
class WindowKeys extends InheritedWidget {
  const WindowKeys({super.key, required this.node, required super.child});

  final FocusNode node;

  static void take(BuildContext context) => context
      .getInheritedWidgetOfExactType<WindowKeys>()
      ?.node
      .requestFocus();

  @override
  bool updateShouldNotify(WindowKeys old) => old.node != node;
}

/// Where a "not done" button puts what P opens (Z11): the row it is in, else
/// the page's scope.
abstract interface class NotDoneHost {
  abstract VoidCallback? askNotDone;

  /// Closes the panel open now, which Esc does before anything else; null
  /// when none is.
  static VoidCallback? closePanel;

  static NotDoneHost? of(BuildContext context) {
    NotDoneHost? host;
    context.visitAncestorElements((e) {
      if (e is StatefulElement && e.state is NotDoneHost) {
        host = e.state as NotDoneHost;
      }
      return host == null;
    });
    return host;
  }
}

/// Gives the rows under it their scope's [KeyListController].
class KeyListScope extends InheritedNotifier<KeyListController> {
  const KeyListScope({
    super.key,
    required KeyListController controller,
    required super.child,
  }) : super(notifier: controller);

  /// The rows under it are no rows of the page's list (a task's steps in the
  /// preview beside that list, Z10).
  const KeyListScope.none({super.key, required super.child})
    : super(notifier: null);

  /// Whether [context] is in such a part: Tab there goes on through it, not
  /// to the row under the page's cursor.
  static bool isAside(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<KeyListScope>();
    return scope != null && scope.notifier == null;
  }

  static KeyListController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KeyListScope>()?.notifier;
}

/// One row of a section's list, for the keys (A24): ↑ ↓ put the cursor on
/// it (a ring around it, and it scrolls into view), Enter calls [onOpen],
/// Space [onDone], ⌘⌫ [onDelete], E [onEdit]. A null action leaves that key to the rest
/// of the window. [onDone] and [onDelete] finish when their write does, so
/// the list takes no second one meanwhile (D6).
///
/// The row's own buttons and links (its reactions) are out of the window's
/// Tab order unless the cursor is on the row (A28 D4): Tab no longer walks
/// every row's buttons, and on the row under the cursor Tab and ⇧Tab go
/// round its [KeyRowState.reactions].
class KeyRow extends StatefulWidget {
  const KeyRow({
    super.key,
    required this.index,
    required this.id,
    this.onOpen,
    this.onDone,
    this.onDelete,
    this.onEdit,
    this.copyText,
    this.frame = true,
    required this.child,
  });

  /// Whether the row draws the cursor's frame around itself. A row whose
  /// part shows the cursor (a conversation's bubble, A33) turns it off and
  /// asks [isCurrent].
  final bool frame;

  /// Whether the row around [context] is under the cursor.
  static bool isCurrent(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CurrentRow>()?.current ??
      false;

  /// What ⌘C copies with the cursor on the row and no text selected (A33):
  /// a message of a conversation. Null leaves ⌘C to the rest.
  final String? copyText;

  /// The row's place in its section's list, from 0.
  final int index;

  /// What the row shows (an item's, a meal's, a routine's id), unique in
  /// its list: the cursor follows it.
  final String id;
  final VoidCallback? onOpen;
  final Future<void> Function()? onDone;
  final Future<void> Function()? onDelete;

  /// E (Z7 D1): opens the row's thing for editing.
  final VoidCallback? onEdit;
  final Widget child;

  @override
  State<KeyRow> createState() => KeyRowState();
}

class KeyRowState extends State<KeyRow> implements NotDoneHost {
  @override
  VoidCallback? askNotDone;

  KeyListController? _list;
  bool _wasCurrent = false;

  /// Above the row's content: never focused itself, it holds the row's
  /// reactions and keeps them out of Tab unless the row is under the cursor.
  final FocusNode _node = FocusNode(
    debugLabel: 'key row',
    skipTraversal: true,
    canRequestFocus: false,
  );

  KeyRow get row => widget;

  /// The row's buttons and links that can take the focus, in reading order
  /// (top to bottom, then left to right).
  List<FocusNode> get reactions {
    final nodes = [
      for (final n in _node.descendants)
        if (n is! FocusScopeNode &&
            n.canRequestFocus &&
            !n.skipTraversal &&
            n.context != null)
          n,
    ];
    nodes.sort((a, b) {
      final ra = a.rect, rb = b.rect;
      final dy = (ra.top - rb.top).round();
      if (dy.abs() > 4) return dy;
      return ra.left.compareTo(rb.left);
    });
    return nodes;
  }

  /// The row's top and bottom in its scroll view's offsets, with the view's
  /// position, when the row is in one.
  ({double top, double bottom, ScrollPosition position})? _extent() {
    final box = context.findRenderObject();
    final scrollable = Scrollable.maybeOf(context);
    if (box is! RenderBox || !box.hasSize || scrollable == null) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return null;
    final top = viewport.getOffsetToReveal(box, 0).offset;
    return (
      top: top,
      bottom: top + box.size.height,
      position: scrollable.position,
    );
  }

  /// Scrolls through the row when it is taller than the view and the way
  /// [delta] points still hides part of it (A33). True when it scrolled.
  bool scrollWithin(int delta) {
    final e = _extent();
    if (e == null) return false;
    final p = e.position;
    final view = p.viewportDimension;
    final shownTop = p.pixels, shownBottom = p.pixels + view;
    // Only a row on screen: one scrolled away is gone to, not read.
    if (e.bottom <= shownTop || e.top >= shownBottom) return false;
    final step = view * 0.6;
    double? to;
    if (delta > 0 && e.bottom > shownBottom + 1) {
      to = (p.pixels + step).clamp(p.pixels, e.bottom - view);
    } else if (delta < 0 && e.top < shownTop - 1) {
      to = (p.pixels - step).clamp(e.top, p.pixels);
    }
    if (to == null) return false;
    p.animateTo(
      to.clamp(p.minScrollExtent, p.maxScrollExtent),
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
    );
    return true;
  }

  /// Whether the focus is on one of the row's reactions.
  bool get hasFocus => _node.hasFocus;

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
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = identical(_list?.current, this);
    if (current && !_wasCurrent) {
      final down = _list?.movedDown ?? true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // A row taller than the view shows its top when the cursor comes
        // down to it and its end when it comes up, so the arrows go on
        // reading through it (A33).
        final e = _extent();
        if (e != null && e.bottom - e.top > e.position.viewportDimension) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 120),
            alignment: down ? 0 : 1,
          );
          return;
        }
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
    return Focus(
      focusNode: _node,
      skipTraversal: true,
      canRequestFocus: false,
      // Of no list, its controls are the page's, as any other.
      descendantsAreTraversable: current || _list == null,
      child: Semantics(
        selected: current,
        child: Container(
          foregroundDecoration: current && widget.frame
              ? BoxDecoration(
                  border: Border.all(color: scheme.primary, width: 2),
                  borderRadius: BorderRadius.circular(10),
                )
              : null,
          child: _CurrentRow(current: current, child: widget.child),
        ),
      ),
    );
  }
}

/// Tells a row's parts whether the row is under the cursor.
class _CurrentRow extends InheritedWidget {
  const _CurrentRow({required this.current, required super.child});

  final bool current;

  @override
  bool updateShouldNotify(_CurrentRow old) => old.current != current;
}
