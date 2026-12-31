import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/routines/domain/routine_schedule.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';

/// "Not done" beside "Zrobione", in the owner's words (Z11): "Pomiń" drops
/// the day of a repeating task, "Nie dziś" asks a one-off for another day,
/// "Odpuszczam" ends a someday task.
///
/// The pointer over it, or P, opens a panel with the reasons, none chosen; a
/// click on the button itself acts at once, only "Nie dziś" opens the panel
/// for its day. Everything can be taken back with "Cofnij".
class NotDoneButton extends ConsumerStatefulWidget {
  const NotDoneButton({
    super.key,
    required this.routineId,
    required this.name,
    required this.kind,
    this.scheduledFor,
    this.labelled = false,
    this.enabled = true,
    this.before,
    this.onStored,
  });

  final String routineId;
  final String name;
  final RoutineKind kind;

  /// The day it is due, `YYYY-MM-DD`; needed for a recurring one.
  final String? scheduledFor;

  /// With its word beside the icon, as the buttons of the task's page.
  final bool labelled;
  final bool enabled;

  /// Settles unsaved text first; false when the owner goes back to it.
  final Future<bool> Function()? before;

  /// It was stored, taken back or refused: what shows it is read again. Also
  /// called when the button is gone.
  final VoidCallback? onStored;

  @override
  ConsumerState<NotDoneButton> createState() => _NotDoneButtonState();
}

class _NotDoneButtonState extends ConsumerState<NotDoneButton> {
  static const _openAfter = Duration(milliseconds: 350);
  static const _closeAfter = Duration(milliseconds: 300);

  final _portal = OverlayPortalController();
  final _group = Object();
  final _panelFocus = FocusScopeNode(debugLabel: 'not done');
  final _text = TextEditingController();
  Timer? _timer;
  NotDoneHost? _host;
  NotDoneReason? _reason;

  /// Opened by a click or P, or used since: the pointer leaving it does not
  /// close it.
  bool _held = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = NotDoneHost.of(context);
    if (identical(host, _host)) return;
    if (_host?.askNotDone == _askByKey) _host?.askNotDone = null;
    _host = host?..askNotDone = _askByKey;
  }

  @override
  void didUpdateWidget(NotDoneButton old) {
    super.didUpdateWidget(old);
    // The row shows another task now.
    if (old.routineId != widget.routineId ||
        old.scheduledFor != widget.scheduledFor) {
      _reason = null;
      _text.clear();
      _held = false;
      _timer?.cancel();
      if (_portal.isShowing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _close();
        });
      }
    }
  }

  @override
  void dispose() {
    if (_host?.askNotDone == _askByKey) _host?.askNotDone = null;
    if (NotDoneHost.closePanel == _close) NotDoneHost.closePanel = null;
    _timer?.cancel();
    _panelFocus.dispose();
    _text.dispose();
    super.dispose();
  }

  bool get _enabled => widget.enabled && !_busy;

  String get _word => switch (widget.kind) {
    RoutineKind.recurring => 'Pomiń',
    RoutineKind.oneOff => _ahead ? 'Przełóż' : 'Nie dziś',
    RoutineKind.someday => 'Odpuszczam',
  };

  IconData get _icon => switch (widget.kind) {
    RoutineKind.recurring => Icons.remove_circle_outline,
    RoutineKind.oneOff => Icons.edit_calendar_outlined,
    RoutineKind.someday => Icons.do_not_disturb_on_outlined,
  };

  DateTime get _today {
    final n = ref.read(routinesClockProvider)();
    return DateTime(n.year, n.month, n.day);
  }

  /// A one-off of a day still to come.
  bool get _ahead =>
      (widget.scheduledFor ?? '').compareTo(formatRoutineDay(_today)) > 0;

  void _askByKey() {
    if (_enabled) _open(held: true, focus: true);
  }

  void _open({required bool held, bool focus = false}) {
    _timer?.cancel();
    if (!_enabled) return;
    setState(() => _held = _held || held);
    if (!_portal.isShowing) {
      if (NotDoneHost.closePanel != _close) NotDoneHost.closePanel?.call();
      _portal.show();
      NotDoneHost.closePanel = _close;
    }
    if (focus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_portal.isShowing) return;
        _panelFocus.requestFocus();
        if (_panelFocus.focusedChild == null) _panelFocus.nextFocus();
      });
    }
  }

  void _close() {
    _timer?.cancel();
    if (NotDoneHost.closePanel == _close) NotDoneHost.closePanel = null;
    if (!_portal.isShowing) return;
    // The window's keys work on once the panel's focus is gone with it.
    if (_panelFocus.hasFocus) WindowKeys.take(context);
    _portal.hide();
    setState(() {
      _held = false;
      _reason = null;
      _text.clear();
    });
  }

  void _entered() {
    _timer?.cancel();
    if (!_portal.isShowing) {
      _timer = Timer(_openAfter, () => mounted ? _open(held: false) : null);
    }
  }

  void _left() {
    _timer?.cancel();
    if (_portal.isShowing && !_held) {
      _timer = Timer(_closeAfter, () => mounted ? _close() : null);
    }
  }

  void _pressed() {
    if (widget.kind == RoutineKind.oneOff) {
      _open(held: true, focus: true);
    } else {
      _skip();
    }
  }

  NotDoneWhy get _why => _text.text.trim().isEmpty
      ? NotDoneWhy(_reason)
      : NotDoneWhy(_reason, _text.text.trim());

  /// Drops the day of a repeating task, or ends another one undone.
  Future<void> _skip() {
    final day = widget.kind == RoutineKind.recurring
        ? widget.scheduledFor
        : null;
    final why = _why;
    return _run(
      (repo) => repo.resolve(
        widget.routineId,
        OccurrenceStatus.skipped,
        scheduledFor: day,
        why: why,
      ),
      (repo) => repo.unresolve(widget.routineId, scheduledFor: day),
      widget.kind == RoutineKind.recurring ? 'Pominięte' : 'Odpuszczone',
    );
  }

  Future<void> _postpone(DateTime to, [NotDoneWhy? given]) {
    final why = given ?? _why;
    final day = formatRoutineDay(to);
    return _run(
      (repo) => repo.postpone(widget.routineId, day, why: why),
      (repo) => repo.undoPostpone(widget.routineId),
      'Przełożone na ${_short(to)}',
    );
  }

  Future<void> _pick() async {
    // A tap in the calendar is outside the panel and closes it.
    final why = _why;
    // After today, and after the day it is on.
    final due = DateTime.tryParse(widget.scheduledFor ?? '');
    final last = due != null && due.isAfter(_today) ? due : _today;
    final from = DateTime(last.year, last.month, last.day + 1);
    final to = await showDatePicker(
      context: context,
      initialDate: from,
      firstDate: from,
      lastDate: DateTime(from.year + 2, from.month, from.day),
    );
    if (to != null && mounted) await _postpone(to, why);
  }

  Future<void> _run(
    Future<void> Function(RoutinesRepository) call,
    Future<void> Function(RoutinesRepository) undo,
    String done,
  ) async {
    if (_busy) return;
    // The row, or its page, may be gone by the answer.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final repo = ref.read(routinesRepositoryProvider);
    final id = widget.routineId, name = widget.name, stored = widget.onStored;
    void reread() {
      container
        ..invalidate(routineDetailProvider(id))
        ..invalidate(routinesProvider);
      stored?.call();
    }

    _close();
    setState(() => _busy = true);
    if (widget.before case final before?) {
      final day = widget.scheduledFor;
      final go = await before();
      if (!mounted) return;
      if (!go || widget.scheduledFor != day) {
        setState(() => _busy = false);
        if (go) {
          messenger?.showSnackBar(
            const SnackBar(
              content: Text('Termin się zmienił, wybierz jeszcze raz'),
            ),
          );
        }
        return;
      }
    }
    try {
      await call(repo);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('$done: $name'),
            persist: false,
            action: SnackBarAction(
              key: const Key('not-done-undo'),
              label: 'Cofnij',
              onPressed: () async {
                try {
                  await undo(repo);
                } on Object catch (e) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('Nie cofnięto: $e')),
                  );
                }
                reread();
              },
            ),
          ),
        );
    } on RoutineAlreadyResolvedException {
      messenger?.showSnackBar(const SnackBar(content: Text('Już odhaczone')));
    } on RoutineNotActiveException {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Rutyna jest wstrzymana')),
      );
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
    }
    if (mounted) setState(() => _busy = false);
    reread();
  }

  static String _short(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';

  KeyEventResult _onPanelKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _close();
      return KeyEventResult.handled;
    }
    final at = FocusManager.instance.primaryFocus?.context;
    if (at?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowDown:
        _panelFocus.nextFocus();
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowUp:
        _panelFocus.previousFocus();
      case LogicalKeyboardKey.tab:
        return KeyEventResult.ignored;
      case LogicalKeyboardKey.enter ||
              LogicalKeyboardKey.numpadEnter ||
              LogicalKeyboardKey.space
          when !_panelFocus.hasPrimaryFocus:
        // The chip or the button it is on.
        return KeyEventResult.ignored;
      case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete:
        break;
      default:
        // A shortcut of the window works on; a plain key is the list's.
        final keys = HardwareKeyboard.instance;
        if (keys.isMetaPressed || keys.isControlPressed) {
          return KeyEventResult.ignored;
        }
    }
    // None reaches the row under the cursor.
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _enabled ? _pressed : null;
    // The panel stands in for a tooltip; a reader hears the word.
    final button = widget.labelled
        ? OutlinedButton.icon(
            onPressed: onPressed,
            icon: Icon(_icon),
            label: Text(_word),
          )
        : IconButton(
            onPressed: onPressed,
            icon: Icon(_icon, semanticLabel: _word),
          );
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _panel,
      child: TapRegion(
        groupId: _group,
        child: MouseRegion(
          onEnter: (_) => _entered(),
          onExit: (_) => _left(),
          child: button,
        ),
      ),
    );
  }

  /// Beside the button, whole in the window.
  Widget _panel(BuildContext context) {
    final box = this.context.findRenderObject();
    final over = Overlay.of(this.context).context.findRenderObject();
    final button = box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero, ancestor: over) & box.size
        : Rect.zero;
    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _BesideButton(button),
        child: TapRegion(
          groupId: _group,
          onTapOutside: (_) => _close(),
          child: MouseRegion(
            onEnter: (_) => _timer?.cancel(),
            onExit: (_) => _left(),
            child: KeyListScope.none(
              child: FocusScope(
                node: _panelFocus,
                onKeyEvent: _onPanelKey,
                child: SingleChildScrollView(child: _content(context)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final small = Theme.of(context).textTheme.labelMedium;
    final day = widget.scheduledFor;
    ChoiceChip chip(NotDoneReason? r, String label) => ChoiceChip(
      key: Key('not-done-reason-${r?.wire ?? 'none'}'),
      label: Text(label),
      selected: _reason == r,
      onSelected: (_) {
        setState(() {
          _reason = r;
          _held = true;
          if (r != NotDoneReason.other) _text.clear();
        });
        if (!_panelFocus.hasFocus) _panelFocus.requestFocus();
      },
    );
    final letGo = FilledButton.tonal(
      key: const Key('not-done-skip'),
      onPressed: _skip,
      child: Text(
        widget.kind == RoutineKind.recurring ? 'Pomiń' : 'Odpuszczam',
      ),
    );
    return Material(
      key: const Key('not-done-panel'),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 380,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Dlaczego?', style: small),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                chip(null, 'Bez powodu'),
                for (final r in NotDoneReason.values) chip(r, r.label),
              ],
            ),
            if (_reason == NotDoneReason.other)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  key: const Key('not-done-text'),
                  controller: _text,
                  autofocus: true,
                  maxLength: 500,
                  // On to the buttons, not out of the panel.
                  onEditingComplete: _panelFocus.nextFocus,
                  decoration: const InputDecoration(
                    isDense: true,
                    counterText: '',
                    hintText: 'Swoimi słowami (nieobowiązkowe)',
                  ),
                ),
              ),
            const SizedBox(height: 12),
            if (widget.kind == RoutineKind.oneOff) ...[
              Text('Zrobię to', style: small),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (n, label) in const [
                    (1, 'Jutro'),
                    (3, 'Za 3 dni'),
                    (7, 'Za tydzień'),
                  ])
                    if (DateTime(_today.year, _today.month, _today.day + n)
                        case final to
                        when formatRoutineDay(to).compareTo(day ?? '') > 0)
                      FilledButton.tonal(
                        key: Key('not-done-in-$n'),
                        onPressed: () => _postpone(to),
                        child: Text(label),
                      ),
                  OutlinedButton(
                    key: const Key('not-done-pick'),
                    onPressed: _pick,
                    child: const Text('Inny dzień…'),
                  ),
                ],
              ),
              const Divider(height: 24),
              Row(
                children: [
                  letGo,
                  const SizedBox(width: 10),
                  Flexible(child: Text('kończy zadanie', style: small)),
                ],
              ),
            ] else
              letGo,
          ],
        ),
      ),
    );
  }
}

/// Under the button when it fits there, else over it, else beside it; never
/// out of the window.
class _BesideButton extends SingleChildLayoutDelegate {
  const _BesideButton(this.button);

  final Rect button;

  static const _edge = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.deflate(const EdgeInsets.all(_edge)).loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    double inside(double v, double max) =>
        v.clamp(_edge, max < _edge ? _edge : max);
    final maxX = size.width - child.width - _edge;
    final maxY = size.height - child.height - _edge;
    final right = button.center.dx > size.width / 2;
    final x = right ? button.right - child.width : button.left;
    if (button.bottom <= maxY) return Offset(inside(x, maxX), button.bottom);
    if (button.top - child.height >= _edge) {
      return Offset(inside(x, maxX), button.top - child.height);
    }
    final beside = right ? button.left - child.width : button.right;
    return Offset(inside(beside, maxX), inside(button.top, maxY));
  }

  @override
  bool shouldRelayout(_BesideButton old) => old.button != button;
}
