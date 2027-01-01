import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/menu_bar/menu_bar_presence.dart';
import 'package:desk_agent/core/menu_bar/window_mode.dart';
import 'package:desk_agent/core/desk_messenger.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/app/desk_selection.dart';
import 'package:desk_agent/app/focus_ring.dart';
import 'package:desk_agent/core/shortcuts/desk_shortcuts.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/core/text_size.dart';
import 'package:desk_agent/features/menu_bar/quick_ask_controller.dart';
import 'package:desk_agent/features/settings/settings_screen.dart';
import 'package:desk_agent/app/command_palette.dart';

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

  DeskTabs get _tabs => _ref.read(deskTabsProvider);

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
      DeskCommand.palette ||
      DeskCommand.escape ||
      DeskCommand.back ||
      DeskCommand.newTab => true,
      DeskCommand.forward => _ref.read(forwardHistoryProvider).canGoForward,
      // The last tab is not closed: ⌘W does nothing there (Z2 D6).
      DeskCommand.closeTab ||
      DeskCommand.nextTab ||
      DeskCommand.previousTab => _tabs.tabs.length > 1,
      DeskCommand.reopenTab => _tabs.closed.isNotEmpty,
      DeskCommand.newItem => _targets.resolve((s) => s.scope.onNew) != null,
      DeskCommand.newOther =>
        _targets.resolve((s) => s.scope.onNewOther) != null,
      DeskCommand.edit => _edit != null,
      DeskCommand.notDone => _notDone != null,
      DeskCommand.save => _targets.resolve((s) => s.scope.onSave) != null,
      DeskCommand.focusField =>
        _targets.resolve((s) => s.scope.onFocusField) != null ||
            _pageFields.isNotEmpty,
      // In a form, save it; on a list row, open it in a new tab (Z2 D10).
      DeskCommand.submit =>
        _formSubmit != null ||
            (!_focusOnControl() &&
                _targets.list?.current?.row.onOpen != null),
      DeskCommand.undo => _undoAction != null,
      DeskCommand.refresh => _targets.resolve((s) => s.scope.onRefresh) != null,
      DeskCommand.favourite =>
        _targets.resolve((s) => s.scope.onFavourite) != null,
      DeskCommand.side => _targets.resolve((s) => s.scope.onSide) != null,
      DeskCommand.link => _targets.resolve((s) => s.scope.onLink) != null,
      DeskCommand.copyAnswer => _lastAnswer != null,
      // Selected text (the focus in its selection area) copies itself.
      DeskCommand.copyItem =>
        !_focusOnControl() && _targets.list?.current?.row.copyText != null,
      DeskCommand.up || DeskCommand.down => _targets.list != null,
      DeskCommand.earlier || DeskCommand.later =>
        _targets.resolve((s) => s.scope.onStep) != null,
      DeskCommand.open =>
        !_focusOnControl() && _targets.list?.current?.row.onOpen != null,
      DeskCommand.done => !_focusOnControl() && _listWrite((r) => r.onDone),
      DeskCommand.delete => _listWrite((r) => r.onDelete),
      // Tab: the reactions of the row under the cursor; with no row under
      // it, the cursor to the first row (A29). On a row without reactions
      // Tab does nothing: it never wanders off into the header or the rail.
      DeskCommand.nextReaction =>
        !_aside &&
            (_reactions.isNotEmpty || _rowUnderCursor || _tabEntersList),
      DeskCommand.previousReaction =>
        !_aside && (_reactions.isNotEmpty || _rowUnderCursor),
      DeskCommand.textBigger ||
      DeskCommand.textSmaller ||
      DeskCommand.textNormal => true,
    };
  }

  /// A button, a chip or selectable text has the keyboard focus (after Tab,
  /// or a click into an answer's text): Enter and Space are its own, not the
  /// list cursor's (A24 D11). The window's own node and a page's scope (what
  /// has the focus when nothing in particular does) are not controls, nor
  /// is the section's selection area after a click with nothing selected
  /// (A34 D1).
  bool _focusOnControl() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode) return false;
    if (_ref.read(deskSelectionProvider).idle(focus)) return false;
    return !identical(focus, _window);
  }

  /// The focus is in a part beside the list (the preview of a matter's page).
  bool get _aside {
    final at = FocusManager.instance.primaryFocus?.context;
    return at != null && at.mounted && KeyListScope.isAside(at);
  }

  /// A row of the list is under the cursor.
  bool get _rowUnderCursor => _targets.list?.current != null;

  /// Tab with nothing focused and no row under the cursor puts the cursor on
  /// the first row, unless the view sends Tab elsewhere first (A29).
  bool get _tabEntersList {
    if (_focusOnControl()) return false;
    final scope = _targets.listScope;
    return scope != null &&
        scope.scope.tabEntersList &&
        scope.list.current == null;
  }

  /// What E edits (Z7 D1): the row under the cursor, when there is one, and
  /// nothing when that row has nothing to edit; else what the page shows.
  VoidCallback? get _edit {
    final row = _targets.list?.current?.row;
    return row != null ? row.onEdit : _targets.resolve((s) => s.scope.onEdit);
  }

  /// What P asks about (Z11): as E, the row under the cursor first.
  VoidCallback? get _notDone {
    final row = _targets.list?.current;
    return row != null
        ? row.askNotDone
        : _targets.resolve((s) => s.askNotDone);
  }

  /// The text fields of the page shown, in reading order (A29).
  List<FocusNode> get _pageFields =>
      textFieldsOf(topRoute(currentSectionNavigator(_ref)));

  /// The save of the form the cursor is in (A29).
  VoidCallback? get _formSubmit =>
      formSubmitAt(FocusManager.instance.primaryFocus?.context);

  /// The "Cofnij" of the message shown, when it has one and it was not
  /// pressed yet (A29).
  VoidCallback? get _undoAction {
    final root = _ref.read(scaffoldMessengerKeyProvider).currentContext;
    if (root == null) return null;
    SnackBarAction? found;
    void visit(Element e) {
      final w = e.widget;
      // A message already closing (its Cofnij clicked) is not undone again.
      if (w is SnackBarAction &&
          _undone[w] != true &&
          e.findAncestorWidgetOfExactType<DeskSnackBar>()?.animation?.status !=
              AnimationStatus.reverse) {
        found = w;
      }
      e.visitChildren(visit);
    }

    root.visitChildElements(visit);
    final action = found;
    if (action == null) return null;
    return () {
      _undone[action] = true;
      action.onPressed();
      _ref
          .read(scaffoldMessengerKeyProvider)
          .currentState
          ?.hideCurrentSnackBar(reason: SnackBarClosedReason.action);
    };
  }

  /// A message is shown at the bottom, and is not closing already (Z3 D3).
  bool get _messageShown {
    final root = _ref.read(scaffoldMessengerKeyProvider).currentContext;
    if (root == null) return false;
    var shown = false;
    void visit(Element e) {
      if (shown) return;
      final w = e.widget;
      if (w is SnackBar) {
        final status = w.animation?.status;
        shown =
            status != AnimationStatus.reverse &&
            status != AnimationStatus.dismissed;
        return;
      }
      e.visitChildren(visit);
    }

    root.visitChildElements(visit);
    return shown;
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
        showShortcutList(_ref, here: hereKeys());
      case DeskCommand.palette:
        showCommandPalette(_ref, here: _hereActions());
      case DeskCommand.newItem:
        _targets.resolve((s) => s.scope.onNew)?.call();
      case DeskCommand.newOther:
        _targets.resolve((s) => s.scope.onNewOther)?.call();
      case DeskCommand.edit:
        _edit?.call();
      case DeskCommand.save:
        _targets.resolve((s) => s.scope.onSave)?.call();
      case DeskCommand.focusField:
        _focusField();
      case DeskCommand.submit:
        final save = _formSubmit;
        if (save != null) {
          save();
        } else {
          final open = _targets.list?.current?.row.onOpen;
          if (open != null) _ref.read(newTabArmProvider).during(open);
        }
      case DeskCommand.undo:
        _undoAction?.call();
      case DeskCommand.refresh:
        _targets.resolve((s) => s.scope.onRefresh)?.call();
      case DeskCommand.earlier:
        _targets.resolve((s) => s.scope.onStep)?.call(-1);
      case DeskCommand.later:
        _targets.resolve((s) => s.scope.onStep)?.call(1);
      case DeskCommand.favourite:
        _targets.resolve((s) => s.scope.onFavourite)?.call();
      case DeskCommand.side:
        _targets.resolve((s) => s.scope.onSide)?.call();
      case DeskCommand.link:
        _targets.resolve((s) => s.scope.onLink)?.call();
      case DeskCommand.back:
        goBack(_ref);
      case DeskCommand.forward:
        goForward(_ref);
      case DeskCommand.escape:
        _escape();
      case DeskCommand.copyAnswer:
        _copy(_lastAnswer);
      case DeskCommand.copyItem:
        _copy(_targets.list?.current?.row.copyText, said: 'Skopiowano wiadomość');
      case DeskCommand.up:
        // A reaction picked by Tab gives the focus back (A28 D4).
        if (_focusOnControl()) _focusWindow();
        _targets.list?.move(-1);
      case DeskCommand.down:
        if (_focusOnControl()) _focusWindow();
        _targets.list?.move(1);
      case DeskCommand.nextReaction:
        if (_reactions.isNotEmpty) {
          _cycleReaction(1);
        } else if (!_rowUnderCursor) {
          _targets.list?.move(1);
        }
      case DeskCommand.previousReaction:
        _cycleReaction(-1);
      case DeskCommand.open:
        _targets.list?.current?.row.onOpen?.call();
      case DeskCommand.notDone:
        _notDone?.call();
      case DeskCommand.done:
        final list = _targets.list;
        list?.act(list.current?.row.onDone);
      case DeskCommand.delete:
        final list = _targets.list;
        list?.act(list.current?.row.onDelete);
      case DeskCommand.newTab:
        _newTab();
      case DeskCommand.closeTab:
        _tabs.closeAsked(_tabs.active);
      case DeskCommand.nextTab:
        _tabs.next();
      case DeskCommand.previousTab:
        _tabs.previous();
      case DeskCommand.reopenTab:
        _tabs.reopen();
      case DeskCommand.textBigger:
      case DeskCommand.textSmaller:
      case DeskCommand.textNormal:
      // Run above, in the popover too.
    }
    return true;
  }

  /// ⌘T (Z2 D6): a new tab on Dziś, and over it the ⌘K picker, to say
  /// where it goes. The picker opens once the new tab is the window's.
  Future<void> _newTab() async {
    // A second ⌘T before the picker is up opens nothing more (review of Z2,
    // finding 11).
    if (_pickerPending) return;
    _pickerPending = true;
    _tabs.open();
    try {
      await WidgetsBinding.instance.endOfFrame;
    } finally {
      _pickerPending = false;
    }
    showCommandPalette(_ref, here: _hereActions());
  }

  /// Static: the window's bindings and the menu bar each make their own
  /// [DeskCommands].
  static var _pickerPending = false;

  /// ⌘L (A29): from outside a text field, the field the view names for it
  /// (a thread's, Zakupy's add field), else the page's first; from a field,
  /// the next field of the page, round and round.
  void _focusField() {
    if (!focusInText()) {
      final own = _targets.resolve((s) => s.scope.onFocusField);
      if (own != null) {
        own();
        return;
      }
    }
    focusNextField(_pageFields);
  }

  /// The view's actions for the palette (A32): its ⌘N and ⌘R by their
  /// names, then the page's buttons outside the rows.
  List<PaletteEntry> _hereActions() {
    final onNew = _targets.resolve((s) => s.scope.onNew);
    final newLabel = _targets.resolve((s) => s.scope.newLabel) ?? 'Nowe';
    final onNewOther = _targets.resolve((s) => s.scope.onNewOther);
    final newOtherLabel =
        _targets.resolve((s) => s.scope.newOtherLabel) ?? 'Drugie nowe';
    final onRefresh = _targets.resolve((s) => s.scope.onRefresh);
    final favourite = _targets.resolve(
      (s) => s.scope.onFavourite == null
          ? null
          : (s.scope.favouriteLabel ?? 'Ulubione', s.scope.onFavourite!),
    );
    final own = [
      if (onNew != null) PaletteEntry(newLabel, 'Tutaj · ⌘N', onNew),
      if (onNewOther != null)
        PaletteEntry(newOtherLabel, 'Tutaj · ⌘⇧N', onNewOther),
      if (onRefresh != null) PaletteEntry('Odśwież', 'Tutaj · ⌘R', onRefresh),
      if (favourite != null)
        PaletteEntry(favourite.$1, 'Tutaj · ⌘D', favourite.$2),
    ];
    final navigator = currentSectionNavigator(_ref);
    final buttons = navigator == null
        ? const <PaletteEntry>[]
        : pageActions(topRoute(navigator));
    final names = {for (final e in own) e.label};
    return [...own, ...buttons.where((b) => !names.contains(b.label))];
  }

  /// The keys of the view shown, for the "Tutaj" group of ⌘/ (A29).
  List<(String, String)> hereKeys() {
    String keys(DeskCommand c) => shortcutFor(DeskIntent(c)).keys;
    final list = _targets.list;
    final newLabel = _targets.resolve(
      (s) => s.scope.onNew == null ? null : (s.scope.newLabel ?? 'Nowe'),
    );
    final navigator = currentSectionNavigator(_ref);
    final canBack =
        (navigator?.canPop() ?? false) ||
        _ref
            .read(sectionHistoryProvider)
            .canGoBack(_ref.read(selectedSectionProvider));
    return [
      if (newLabel != null) ('${keys(DeskCommand.newItem)} C', newLabel),
      if (_edit != null)
        (
          keys(DeskCommand.edit),
          _targets.list?.current != null ? 'Edytuj wiersz' : 'Edytuj',
        ),
      if (_targets.resolve((s) => s.scope.onSave) != null)
        (keys(DeskCommand.save), 'Zapisz zmiany'),
      if (_targets.resolve(
            (s) => s.scope.onNewOther == null
                ? null
                : (s.scope.newOtherLabel ?? 'Drugie nowe'),
          )
          case final other?)
        (keys(DeskCommand.newOther), other),
      if (_pageFields.isNotEmpty)
        (keys(DeskCommand.focusField), 'Do pola; drugi raz: następne pole'),
      if (_targets.resolve((s) => s.scope.onRefresh) != null)
        (keys(DeskCommand.refresh), 'Odśwież'),
      if (_targets.resolve(
            (s) => s.scope.onFavourite == null
                ? null
                : (s.scope.favouriteLabel ?? 'Ulubione'),
          )
          case final label?)
        (keys(DeskCommand.favourite), label),
      if (_targets.resolve((s) => s.scope.onSide) != null)
        (keys(DeskCommand.side), 'Panel obok: pokaż albo schowaj'),
      if (_targets.resolve((s) => s.scope.onLink) != null)
        (keys(DeskCommand.link), 'Wstaw link do notatki albo wpisu'),
      if (_targets.resolve((s) => s.scope.onStep) != null)
        ('← →', 'Wcześniej, później'),
      if (list != null) ...[
        ('↑ ↓', 'Wiersz wyżej, niżej'),
        (
          'Tab',
          list.current == null && _tabEntersList
              ? 'Kursor na pierwszy wiersz, potem przyciski wiersza'
              : 'Przyciski wiersza pod kursorem (⇧Tab wstecz)',
        ),
        ('↩ Spacja ⌘⌫', 'Otwórz, zrobione, usuń: gdy wiersz to ma'),
      ],
      if (_undoAction != null)
        (keys(DeskCommand.undo), 'Cofnij ostatnią akcję'),
      if (_lastAnswer != null)
        (keys(DeskCommand.copyAnswer), 'Kopiuj ostatnią odpowiedź'),
      if (canBack) (keys(DeskCommand.back), 'Wstecz'),
      if (_ref.read(forwardHistoryProvider).canGoForward)
        (keys(DeskCommand.forward), 'Dalej'),
    ];
  }

  /// Esc: an answer being written stops first; then the cursor leaves its
  /// text field or the button it is on, so the list keys work again; then a
  /// page goes back. A page
  /// with text being typed (a thread's draft, Settings) is left only by a
  /// second Esc, so one press never throws the text away (A24 D9).
  void _escape() {
    if (NotDoneHost.closePanel case final close?) {
      close();
      return;
    }
    if (_targets.resolve(
          (s) => s.scope.stopAnswer?.call() == true ? true : null,
        ) ??
        false) {
      return;
    }
    // The message at the bottom goes before anything is left (Z3 D3).
    if (_messageShown) {
      _ref
          .read(scaffoldMessengerKeyProvider)
          .currentState
          ?.hideCurrentSnackBar();
      return;
    }
    // The cursor leaves a text field, or a button Tab put it on (A28 D4),
    // before the page is left.
    if (focusInText() || _focusOnControl()) {
      _focusWindow();
      return;
    }
    // The cursor leaves a list that has somewhere to go, a conversation's
    // history back to its field, before the page is left (A33).
    final scope = _targets.listScope;
    if (scope != null &&
        scope.scope.leaveList != null &&
        scope.list.current != null) {
      scope.list.leave();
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

  void _copy(String? text, {String said = 'Skopiowano odpowiedź agenta'}) {
    if (text == null) return;
    Clipboard.setData(ClipboardData(text: text));
    if (_popover) return;
    _ref.read(scaffoldMessengerKeyProvider).currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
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
  if (pageRequestOf(top) is SettingsPageRequest) return;
  navigator.push(
    deskPageRoute<void>(
      const SettingsPageRequest(),
      (_) => const SettingsScreen(),
    ),
  );
}

/// The "Cofnij" buttons ⌘Z has pressed already: the message stays a moment
/// on its way out, and a second ⌘Z must not take the action back twice.
final Expando<bool> _undone = Expando('undone');

/// ⌘/: the list of shortcuts, grouped as in the menu bar; [here] first, the
/// keys of the view shown (A29).
void showShortcutList(WidgetRef ref, {List<(String, String)> here = const []}) {
  final context = ref.read(rootNavigatorKeyProvider).currentContext;
  if (context == null) return;
  showDialog<void>(
    context: context,
    builder: (_) => ShortcutList(here: here),
  );
}

/// Where the list of shortcuts breaks into its second column (F10): the
/// number of groups in the first, so that the taller column is as short as
/// it can be. [heights] are the groups' heights in rows, in order; a group
/// is never split.
int shortcutColumns(List<int> heights) {
  if (heights.length < 2) return heights.length;
  final total = heights.fold(0, (a, b) => a + b);
  var best = 1;
  var bestTaller = total;
  var first = 0;
  for (var i = 1; i < heights.length; i++) {
    first += heights[i - 1];
    final taller = first > total - first ? first : total - first;
    if (taller < bestTaller) {
      bestTaller = taller;
      best = i;
    }
  }
  return best;
}

/// The list of the desk's shortcuts (⌘/), from the same table as the keys
/// and the menu bar. ↑ ↓, PageUp, PageDown, Home and End scroll it (A29).
class ShortcutList extends StatefulWidget {
  const ShortcutList({super.key, this.here = const []});

  /// The keys of the view the list was opened over: the group "Tutaj".
  final List<(String, String)> here;

  @override
  State<ShortcutList> createState() => _ShortcutListState();
}

class _ShortcutListState extends State<ShortcutList> {
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'shortcut list');

  @override
  void initState() {
    super.initState();
    // The list scrolls by keys; the ring would frame the whole list.
    excludeFromFocusRing(_focus);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final p = _scroll.position;
    final page = p.viewportDimension * 0.9;
    final double? to = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => p.pixels + 48,
      LogicalKeyboardKey.arrowUp => p.pixels - 48,
      LogicalKeyboardKey.pageDown => p.pixels + page,
      LogicalKeyboardKey.pageUp => p.pixels - page,
      LogicalKeyboardKey.home => p.minScrollExtent,
      LogicalKeyboardKey.end => p.maxScrollExtent,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    _scroll.jumpTo(to.clamp(p.minScrollExtent, p.maxScrollExtent));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    // A row's keys: one, or a section's two (⌘1 and ⌃D).
    Widget row(List<String> keys, String label) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Wrap(
              spacing: 10,
              children: [for (final k in keys) Text(k, style: keyStyle)],
            ),
          ),
          Expanded(child: Text(label)),
        ],
      ),
    );
    Widget heading(String label) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(label, style: theme.textTheme.titleSmall),
    );
    // The groups in their order, split into two columns of about the same
    // height (F10: "dwie kolumny … bez przewijania"); a narrow window keeps
    // one.
    // A section's ⌘ digit and its Ctrl letter share a row: the two groups
    // of the menu bar repeat the same sections.
    List<String> keysOf(DeskSection section, DeskShortcutGroup group) => [
      for (final s in deskShortcuts)
        if (s.group == group && s.intent.section == section) s.keys,
    ];
    final groups = <(String, List<(List<String>, String)>)>[
      if (widget.here.isNotEmpty)
        ('Tutaj', [for (final (keys, label) in widget.here) ([keys], label)]),
      ('Sekcje: ⌘ cyfra albo Ctrl + pierwsza litera', [
        for (final s in DeskSection.values)
          (
            [
              ...keysOf(s, DeskShortcutGroup.sections),
              ...keysOf(s, DeskShortcutGroup.sectionsByControl),
            ],
            s.label,
          ),
      ]),
      for (final group in DeskShortcutGroup.values)
        if (group != DeskShortcutGroup.sections &&
            group != DeskShortcutGroup.sectionsByControl)
          (group.label, [
            for (final s in deskShortcuts.where((s) => s.group == group))
              ([s.keys], s.label),
          ]),
    ];
    final heights = [for (final (_, rows) in groups) rows.length + 2];
    final columns = shortcutColumns(heights);
    // The note under the keys goes to the end of the shorter column.
    final leftHeight = heights.take(columns).fold(0, (a, b) => a + b);
    final noteLeft = leftHeight * 2 <= heights.fold(0, (a, b) => a + b);
    final note = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        'W polu tekstowym jego własne klawisze mają pierwszeństwo: '
        'strzałki, Enter, Spacja, litery, ⌘⌫ i ⌘Z działają w polu. Ctrl + '
        'litera sekcji przełącza sekcję także w polu. Esc wychodzi '
        'z pola. W oknie: ⌘L przechodzi po polach, ⌘↩ zapisuje, '
        'Esc zamyka. ⇧⌘] i ⇧⌘[ to ⌘} i ⌘{. Kliknięcie z ⌘ albo ⌘↩ '
        'na wierszu otwiera go w nowej zakładce. Ta lista przewija się '
        'strzałkami.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.outline,
        ),
      ),
    );
    Widget column(Iterable<int> indexes, {bool withNote = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final i in indexes) ...[
          heading(groups[i].$1),
          for (final (keys, label) in groups[i].$2) row(keys, label),
        ],
        if (withNote) note,
      ],
    );
    final screen = MediaQuery.sizeOf(context).width;
    final two = screen >= 900;
    return AlertDialog(
      // Less frame than a dialog's default, for the rows (F10).
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      title: const Text('Skróty klawiszowe'),
      content: SizedBox(
        width: two ? (screen - 120).clamp(0, 1040).toDouble() : 600,
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: SingleChildScrollView(
            key: const Key('shortcut-list-scroll'),
            controller: _scroll,
            child: two
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        key: const Key('shortcut-column-1'),
                        child: column(
                          Iterable.generate(columns),
                          withNote: noteLeft,
                        ),
                      ),
                      const SizedBox(width: 32),
                      Expanded(
                        key: const Key('shortcut-column-2'),
                        child: column([
                          for (var i = columns; i < groups.length; i++) i,
                        ], withNote: !noteLeft),
                      ),
                    ],
                  )
                : column(Iterable.generate(groups.length), withNote: true),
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

/// ⌘L to the next field of a dialog.
class _DialogFieldIntent extends Intent {
  const _DialogFieldIntent();
}

/// The keys of a dialog (A29): the window's bindings do not reach a dialog,
/// which opens over the whole window on the root navigator, so these sit
/// above it. ⌘L goes round the dialog's fields; ⌘↩ saves the form the
/// cursor is in ([SubmitScope]), else presses the dialog's default button
/// (its last enabled [FilledButton]).
class DialogKeys extends ConsumerWidget {
  const DialogKeys({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Route<Object?>? dialog() {
      final top = topRoute(ref.read(rootNavigatorKeyProvider).currentState);
      return top is PopupRoute<Object?> ? top : null;
    }

    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyL, meta: true):
            _DialogFieldIntent(),
        // A held ⌘↩ must not press the button of the dialog under it too.
        SingleActivator(
          LogicalKeyboardKey.enter,
          meta: true,
          includeRepeats: false,
        ): SubmitIntent(),
      },
      child: Actions(
        actions: {
          _DialogFieldIntent: _CallbackAction<_DialogFieldIntent>(() {
            final fields = textFieldsOf(dialog());
            return fields.isEmpty ? null : () => focusNextField(fields);
          }),
          SubmitIntent: _CallbackAction<SubmitIntent>(
            () => defaultButtonOf(dialog()),
          ),
        },
        child: child,
      ),
    );
  }
}

/// An action enabled while [find] gives something to run.
class _CallbackAction<T extends Intent> extends Action<T> {
  _CallbackAction(this._find);

  final VoidCallback? Function() _find;

  @override
  bool isEnabled(T intent) => _find() != null;

  @override
  Object? invoke(T intent) {
    _find()?.call();
    return null;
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
  void initState() {
    super.initState();
    // The window's own node is nowhere to point at (A29).
    excludeFromFocusRing(_window);
  }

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
          child: WindowKeys(node: _window, child: widget.child),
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
