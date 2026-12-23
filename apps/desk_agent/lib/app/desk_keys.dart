import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/menu_bar/menu_bar_presence.dart';
import 'package:desk_agent/core/menu_bar/window_mode.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/desk_shortcuts.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/core/text_size.dart';
import 'package:desk_agent/features/menu_bar/quick_ask_controller.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';

/// Whether the keyboard focus is in an editable text field. Its own keys win
/// there: the list keys (A24 D1). The Ctrl+letter family switches sections
/// there too (A28 D1).
bool focusInText() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  return context.widget is EditableText ||
      context.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// What the desk's shortcuts do (A24): one handler for the window's key
/// bindings and the macOS menu bar, so a key and a menu item always do the
/// same. [allowed] says whether a command applies now; a key that does not
/// apply goes on to the rest of the window (a text field, a focused button).
class DeskCommands {
  DeskCommands(this._ref, {FocusNode? window}) : _window = window;

  final WidgetRef _ref;

  /// The window's own focus node, under the bindings: Esc leaves a text
  /// field for it, so the next key still reaches the bindings.
  final FocusNode? _window;

  bool get _popover => _ref.read(windowModeProvider) == DeskWindowMode.popover;

  /// A dialog or a menu is open over the whole window (on the root
  /// navigator, which the window's bindings do not reach): the menu bar's
  /// items wait until it closes.
  bool get _dialogOpen =>
      _ref.read(rootNavigatorKeyProvider).currentState?.canPop() ?? false;

  ShortcutTargets get _targets => _ref.read(shortcutTargetsProvider);

  bool allowed(DeskIntent intent) {
    if (_dialogOpen) return false;
    if (intent.yieldsToText && focusInText()) return false;
    final command = intent.command;
    final size = _ref.read(textSizeProvider.notifier);
    switch (command) {
      case DeskCommand.textBigger:
        return size.canGrow;
      case DeskCommand.textSmaller:
        return size.canShrink;
      case DeskCommand.textNormal:
        return _ref.read(textSizeProvider) != TextSizeController.normal;
      default:
    }
    if (_popover) {
      return switch (command) {
        DeskCommand.section ||
        DeskCommand.settings ||
        DeskCommand.shortcuts => true,
        DeskCommand.copyAnswer => _popoverAnswer != null,
        DeskCommand.escape =>
          _ref.read(quickAskControllerProvider) is QuickSending,
        _ => false,
      };
    }
    return switch (command) {
      DeskCommand.section ||
      DeskCommand.settings ||
      DeskCommand.shortcuts ||
      DeskCommand.escape ||
      DeskCommand.back => true,
      DeskCommand.newItem => _targets.resolve((s) => s.scope.onNew) != null,
      DeskCommand.focusField =>
        _targets.resolve((s) => s.scope.onFocusField) != null,
      DeskCommand.refresh => _targets.resolve((s) => s.scope.onRefresh) != null,
      DeskCommand.copyAnswer => _lastAnswer != null,
      DeskCommand.up || DeskCommand.down => _targets.list != null,
      DeskCommand.open =>
        !_focusOnControl() && _targets.list?.current?.row.onOpen != null,
      DeskCommand.done => !_focusOnControl() && _listWrite((r) => r.onDone),
      DeskCommand.delete => _listWrite((r) => r.onDelete),
      DeskCommand.nextReaction ||
      DeskCommand.previousReaction => _reactions.isNotEmpty,
      DeskCommand.textBigger ||
      DeskCommand.textSmaller ||
      DeskCommand.textNormal => true,
    };
  }

  /// A button, a chip or selectable text has the keyboard focus (after Tab,
  /// or a click into an answer's text): Enter and Space are its own, not the
  /// list cursor's (A24 D11). The window's own node and a page's scope (what
  /// has the focus when nothing in particular does) are not controls.
  bool _focusOnControl() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode) return false;
    return !identical(focus, _window);
  }

  /// The reactions of the row under the cursor (A28 D4).
  List<FocusNode> get _reactions =>
      _targets.list?.current?.reactions ?? const [];

  /// Tab (+1) or ⇧Tab (−1): the focus to the next or previous reaction of the
  /// row under the cursor, round and round.
  void _cycleReaction(int delta) {
    final nodes = _reactions;
    if (nodes.isEmpty) return;
    final at = nodes.indexWhere(
      (n) => identical(n, FocusManager.instance.primaryFocus),
    );
    final next = at < 0
        ? (delta > 0 ? 0 : nodes.length - 1)
        : (at + delta) % nodes.length;
    nodes[next].requestFocus();
  }

  /// The focus back to the window's own node, so the list keys work again.
  void _focusWindow() {
    final window = _window;
    if (window != null && window.canRequestFocus) {
      window.requestFocus();
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  /// Space or ⌘⌫ applies when the row under the cursor has that act and no
  /// write of the list is on its way (D6).
  bool _listWrite(Future<void> Function()? Function(KeyRow r) act) {
    final list = _targets.list;
    final row = list?.current?.row;
    return list != null && !list.busy && row != null && act(row) != null;
  }

  /// Runs [intent] when it applies; true when it did.
  bool run(DeskIntent intent) {
    if (!allowed(intent)) return false;
    switch (intent.command) {
      case DeskCommand.textBigger:
        _ref.read(textSizeProvider.notifier).grow();
        return true;
      case DeskCommand.textSmaller:
        _ref.read(textSizeProvider.notifier).shrink();
        return true;
      case DeskCommand.textNormal:
        _ref.read(textSizeProvider.notifier).reset();
        return true;
      default:
    }
    if (_popover) {
      _runInPopover(intent);
      return true;
    }
    switch (intent.command) {
      case DeskCommand.section:
        selectSection(_ref, intent.section!);
      case DeskCommand.settings:
        openSettings(_ref);
      case DeskCommand.shortcuts:
        showShortcutList(_ref);
      case DeskCommand.newItem:
        _targets.resolve((s) => s.scope.onNew)?.call();
      case DeskCommand.focusField:
        _targets.resolve((s) => s.scope.onFocusField)?.call();
      case DeskCommand.refresh:
        _targets.resolve((s) => s.scope.onRefresh)?.call();
      case DeskCommand.back:
        goBack(_ref);
      case DeskCommand.escape:
        _escape();
      case DeskCommand.copyAnswer:
        _copy(_lastAnswer);
      case DeskCommand.up:
        // A reaction picked by Tab gives the focus back (A28 D4).
        if (_focusOnControl()) _focusWindow();
        _targets.list?.move(-1);
      case DeskCommand.down:
        if (_focusOnControl()) _focusWindow();
        _targets.list?.move(1);
      case DeskCommand.nextReaction:
        _cycleReaction(1);
      case DeskCommand.previousReaction:
        _cycleReaction(-1);
      case DeskCommand.open:
        _targets.list?.current?.row.onOpen?.call();
      case DeskCommand.done:
        final list = _targets.list;
        list?.act(list.current?.row.onDone);
      case DeskCommand.delete:
        final list = _targets.list;
        list?.act(list.current?.row.onDelete);
      case DeskCommand.textBigger:
      case DeskCommand.textSmaller:
      case DeskCommand.textNormal:
      // Run above, in the popover too.
    }
    return true;
  }

  /// Esc: an answer being written stops first; then the cursor leaves its
  /// text field or the button it is on, so the list keys work again; then a
  /// page goes back. A page
  /// with text being typed (a thread's draft, Settings) is left only by a
  /// second Esc, so one press never throws the text away (A24 D9).
  void _escape() {
    if (_targets.resolve(
          (s) => s.scope.stopAnswer?.call() == true ? true : null,
        ) ??
        false) {
      return;
    }
    // The cursor leaves a text field, or a button Tab put it on (A28 D4),
    // before the page is left.
    if (focusInText() || _focusOnControl()) {
      _focusWindow();
      return;
    }
    currentSectionNavigator(_ref)?.maybePop();
  }

  String? get _lastAnswer {
    final text = _targets.resolve((s) {
      final t = s.scope.lastAnswer?.call();
      return t == null || t.trim().isEmpty ? null : t;
    });
    return text;
  }

  String? get _popoverAnswer {
    final state = _ref.read(quickAskControllerProvider);
    return state is QuickAnswered && state.reply.trim().isNotEmpty
        ? state.reply
        : null;
  }

  void _copy(String? text) {
    if (text == null) return;
    Clipboard.setData(ClipboardData(text: text));
    if (_popover) return;
    _ref.read(scaffoldMessengerKeyProvider).currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Skopiowano odpowiedź agenta')),
      );
  }

  /// In the popover: what opens a part of the full window opens the full
  /// window first; ⌘⇧C copies the popover's answer, Esc stops it.
  Future<void> _runInPopover(DeskIntent intent) async {
    switch (intent.command) {
      case DeskCommand.copyAnswer:
        _copy(_popoverAnswer);
        return;
      case DeskCommand.escape:
        _ref.read(quickAskControllerProvider.notifier).stop();
        return;
      default:
    }
    // The full window first. openFull switches the mode at once and then
    // moves the native window; the command does not wait for the window
    // calls (on the Mac they did not all come back, and the command was
    // lost: A24 D5), only for the frame that shows the shell.
    final presence = _ref.read(menuBarPresenceProvider);
    if (presence.enabled) {
      unawaited(presence.openFull());
    } else {
      _ref.read(windowModeProvider.notifier).state = DeskWindowMode.full;
    }
    await WidgetsBinding.instance.endOfFrame;
    run(intent);
  }
}

/// Settings beside the rail, in the section's area (A18 D1). Once: a second
/// ⌘, with Settings shown does nothing.
void openSettings(WidgetRef ref) {
  final navigator = currentSectionNavigator(ref);
  if (navigator == null) return;
  Route<Object?>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  if (top?.settings.name == SettingsScreen.routeName) return;
  navigator.push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: SettingsScreen.routeName),
      builder: (_) => const SettingsScreen(),
    ),
  );
}

/// ⌘/: the list of shortcuts, grouped as in the menu bar.
void showShortcutList(WidgetRef ref) {
  final context = ref.read(rootNavigatorKeyProvider).currentContext;
  if (context == null) return;
  showDialog<void>(context: context, builder: (_) => const ShortcutList());
}

/// The list of the desk's shortcuts (⌘/), from the same table as the keys
/// and the menu bar.
class ShortcutList extends StatelessWidget {
  const ShortcutList({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Skróty klawiszowe'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final group in DeskShortcutGroup.values) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Text(group.label, style: theme.textTheme.titleSmall),
                ),
                for (final s in deskShortcuts.where((s) => s.group == group))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 90,
                          child: Text(
                            s.keys,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(child: Text(s.label)),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              Text(
                'W polu tekstowym jego własne klawisze mają pierwszeństwo: '
                'strzałki, Enter, Spacja i ⌘⌫ działają w polu. Ctrl + litera '
                'sekcji przełącza sekcję także w polu. Esc wychodzi z pola.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zamknij'),
        ),
      ],
    );
  }
}

/// The window's key bindings (A24 D1): every shortcut of [deskShortcuts],
/// run by [DeskCommands]. Wraps the whole window, the popover too.
class DeskKeys extends ConsumerStatefulWidget {
  const DeskKeys({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DeskKeys> createState() => _DeskKeysState();
}

class _DeskKeysState extends ConsumerState<DeskKeys> {
  /// Never a stop of Tab: an invisible place the focus seemed lost in
  /// (A28 D4).
  final _window = FocusNode(debugLabel: 'desk window', skipTraversal: true);

  @override
  void dispose() {
    _window.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final commands = DeskCommands(ref, window: _window);
    return Shortcuts(
      shortcuts: deskKeyBindings,
      child: Actions(
        actions: {DeskIntent: _DeskAction(commands)},
        // A focused node under the bindings when nothing else has the
        // focus, so a key always reaches them.
        child: Focus(
          focusNode: _window,
          autofocus: true,
          child: widget.child,
        ),
      ),
    );
  }
}

class _DeskAction extends Action<DeskIntent> {
  _DeskAction(this._commands);

  final DeskCommands _commands;

  @override
  bool isEnabled(DeskIntent intent) => _commands.allowed(intent);

  @override
  Object? invoke(DeskIntent intent) => _commands.run(intent);
}
