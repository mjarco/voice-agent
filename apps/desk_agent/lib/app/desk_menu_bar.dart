import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/shortcuts/desk_shortcuts.dart';

/// The macOS menu bar of desk-agent (A24 D2): every shortcut of
/// [deskShortcuts] as a menu item with its keys, so they can be found there;
/// a click runs the same [DeskCommands] as the key. It replaces the stock
/// menu of the Flutter template, whose "Preferences… ⌘," did nothing; the
/// app menu keeps About, Services, Hide and Quit, and Edycja keeps undo, cut,
/// copy, paste and select all for text fields.
///
/// Only on macOS: elsewhere (Linux, the tests) there is no platform menu, and
/// the keys work through the window's bindings alone.
class DeskMenuBar extends ConsumerWidget {
  const DeskMenuBar({super.key, required this.child});

  final Widget child;

  static bool get _enabled =>
      Platform.isMacOS && !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_enabled) return child;
    final commands = DeskCommands(ref);
    return PlatformMenuBar(
      menus: deskMenus((intent) => commands.run(intent)),
      child: child,
    );
  }
}

/// The menus, left to right: desk-agent, Edycja, Sekcja, Idź, Zakładki, Lista,
/// Widok, Okno,
/// Pomoc.
/// [run] is called with the intent of the item picked.
/// [run] answers false when the command did not apply.
List<PlatformMenuItem> deskMenus(Object? Function(DeskIntent intent) run) {
  PlatformMenuItem item(DeskShortcut s, {String? label}) => PlatformMenuItem(
    label: label ?? s.label,
    shortcut: s.activator,
    onSelected: () => run(s.intent),
  );
  List<PlatformMenuItem> group(DeskShortcutGroup g) => [
    for (final s in deskShortcuts.where((s) => s.group == g && s.inMenu))
      item(s),
  ];
  DeskShortcut of(DeskCommand c) => shortcutFor(DeskIntent(c));

  return [
    PlatformMenu(
      label: 'desk-agent',
      menus: [
        const PlatformMenuItemGroup(
          members: [
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.about),
          ],
        ),
        PlatformMenuItemGroup(members: [item(of(DeskCommand.settings))]),
        const PlatformMenuItemGroup(
          members: [
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.servicesSubmenu,
            ),
          ],
        ),
        const PlatformMenuItemGroup(
          members: [
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.hideOtherApplications,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.showAllApplications,
            ),
          ],
        ),
        const PlatformMenuItemGroup(
          members: [
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
          ],
        ),
      ],
    ),
    PlatformMenu(
      label: 'Edycja',
      menus: [
        PlatformMenuItemGroup(
          members: [
            // In a text field the field's undo; elsewhere the "Cofnij" of
            // the last action's message (A29).
            _textItem(
              'Cofnij',
              const SingleActivator(LogicalKeyboardKey.keyZ, meta: true),
              const UndoTextIntent(SelectionChangedCause.keyboard),
              // Outside a text field Cofnij is the desk's alone.
              otherwise: () {
                run(const DeskIntent(DeskCommand.undo));
                return true;
              },
            ),
            _textItem(
              'Ponów',
              const SingleActivator(
                LogicalKeyboardKey.keyZ,
                meta: true,
                shift: true,
              ),
              const RedoTextIntent(SelectionChangedCause.keyboard),
            ),
          ],
        ),
        PlatformMenuItemGroup(
          members: [
            _textItem(
              'Wytnij',
              const SingleActivator(LogicalKeyboardKey.keyX, meta: true),
              CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
            ),
            _textItem(
              'Kopiuj',
              // The same key as the desk's ⌘C (the menu ignores repeats).
              const SingleActivator(
                LogicalKeyboardKey.keyC,
                meta: true,
                includeRepeats: false,
              ),
              CopySelectionTextIntent.copy,
              // With no text selected: the message under the cursor (A33).
              otherwise: () => run(const DeskIntent(DeskCommand.copyItem)),
            ),
            _textItem(
              'Wklej',
              const SingleActivator(LogicalKeyboardKey.keyV, meta: true),
              const PasteTextIntent(SelectionChangedCause.keyboard),
            ),
            _textItem(
              'Zaznacz wszystko',
              const SingleActivator(LogicalKeyboardKey.keyA, meta: true),
              const SelectAllTextIntent(SelectionChangedCause.keyboard),
            ),
          ],
        ),
        PlatformMenuItemGroup(members: group(DeskShortcutGroup.answer)),
      ],
    ),
    PlatformMenu(
      label: 'Sekcja',
      menus: [
        item(of(DeskCommand.newItem)),
        item(of(DeskCommand.newOther)),
        item(of(DeskCommand.focusField)),
        item(of(DeskCommand.submit)),
        item(of(DeskCommand.refresh)),
        item(of(DeskCommand.favourite)),
        item(of(DeskCommand.side)),
        item(of(DeskCommand.link)),
      ],
    ),
    PlatformMenu(
      label: 'Idź',
      menus: [
        // ⌘K finds any place by name (A32).
        PlatformMenuItemGroup(members: [item(of(DeskCommand.palette))]),
        PlatformMenuItemGroup(members: group(DeskShortcutGroup.sections)),
        PlatformMenuItemGroup(
          members: [
            PlatformMenu(
              label: 'Ctrl + pierwsza litera',
              menus: group(DeskShortcutGroup.sectionsByControl),
            ),
          ],
        ),
        PlatformMenuItemGroup(
          members: [
            item(of(DeskCommand.back)),
            item(of(DeskCommand.forward)),
            item(of(DeskCommand.escape)),
          ],
        ),
      ],
    ),
    // As a browser's tabs (Z2 D6).
    PlatformMenu(label: 'Zakładki', menus: group(DeskShortcutGroup.tabs)),
    PlatformMenu(label: 'Lista', menus: group(DeskShortcutGroup.list)),
    PlatformMenu(label: 'Widok', menus: group(DeskShortcutGroup.view)),
    const PlatformMenu(
      label: 'Okno',
      menus: [
        PlatformMenuItemGroup(
          members: [
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.minimizeWindow,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.zoomWindow,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.toggleFullScreen,
            ),
          ],
        ),
        PlatformMenuItemGroup(
          members: [
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.arrangeWindowsInFront,
            ),
          ],
        ),
      ],
    ),
    PlatformMenu(label: 'Pomoc', menus: [item(of(DeskCommand.shortcuts))]),
  ];
}

/// An Edycja item: a click sends [intent] to the focused text field or
/// selection. Its key is handled by the field itself, before the menu.
/// [otherwise] runs instead when the focus is not in a text field, unless
/// it answers false.
PlatformMenuItem _textItem(
  String label,
  SingleActivator shortcut,
  Intent intent, {
  Object? Function()? otherwise,
}) => PlatformMenuItem(
  label: label,
  shortcut: shortcut,
  onSelected: () {
    // [otherwise] answers false when its command did not apply: then the
    // item does what it does for text (a selection copies itself).
    if (otherwise != null && !focusInText() && otherwise() != false) {
      return;
    }
    final context = FocusManager.instance.primaryFocus?.context;
    if (context != null) Actions.maybeInvoke(context, intent);
  },
);
