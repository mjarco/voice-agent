import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:desk_agent/core/navigation.dart';

/// What a keyboard shortcut of the desk does (A24). One list, [deskShortcuts],
/// feeds the window's key bindings, the macOS menu bar and the list of
/// shortcuts (⌘/), so the three never disagree.
enum DeskCommand {
  /// Show a section ([DeskIntent.section]).
  section,

  /// Settings beside the rail.
  settings,

  /// Something new in the section: a conversation, a matter, a task…
  newItem,

  /// ⌘⇧N: the section's second kind of new thing, where it has one: a
  /// matter's page adds a task with ⌘N and opens a mini matter with ⌘⇧N.
  newOther,

  /// E outside a text field: edit the row under the cursor, else the thing
  /// the page shows (Z7 D1).
  edit,

  /// The cursor to the section's conversation field or add field.
  focusField,

  /// Read the section again.
  refresh,

  /// ⌘D: the folder or file shown into Pliki's Ulubione, or out of it (F10).
  favourite,

  /// ⌘\: the panel beside what is written, shown or hidden (Dziennik, Z14).
  side,

  /// ⇧⌘K: a link to another file into what is written (Dziennik, Z16).
  link,

  /// Back to the previous view (⌘[): the page under, else the section
  /// shown before (A28 D3).
  back,

  /// Forward to the view ⌘[ left (⌘], Z2 D8), per tab.
  forward,

  /// Esc: stop an answer being written, else back from a page, else leave
  /// the text field.
  escape,

  /// The list cursor one row up or down.
  up,
  down,

  /// Open the row under the cursor.
  open,

  /// Done for the row under the cursor, with undo.
  done,

  /// P outside a text field: why the row under the cursor, or what the page
  /// shows, is not done (Z11).
  notDone,

  /// Delete or remove the row under the cursor, with undo.
  delete,

  /// Tab and ⇧Tab: the focus to the next or previous reaction (button, link)
  /// of the row under the cursor (A28 D4).
  nextReaction,
  previousReaction,

  /// ← and →: the day or the week before and after, in a view that shows one
  /// (Agenda, Z4; Dziennik, Z6.1).
  earlier,
  later,

  /// Copy the agent's last answer.
  copyAnswer,

  /// ⌘C with no text selected: the row under the cursor, a conversation's
  /// message (A33).
  copyItem,

  /// ⌘↩: save the form or the dialog the cursor is in (A29); outside one,
  /// open the row under the cursor in a new tab (Z2 D10).
  submit,

  /// ⌘S: save what the page shown has unsaved (Z8 D3), wherever the cursor is.
  save,

  /// ⌘Z outside a text field: the "Cofnij" of the last action's message
  /// (A29). In a text field ⌘Z stays the field's own undo.
  undo,

  /// The list of shortcuts.
  shortcuts,

  /// ⌘K: the command palette, finding a section, an action of the view, a
  /// matter, a recipe or a conversation by name (A32).
  palette,

  /// The window's text one step bigger, smaller, or back to normal (A28 D2).
  textBigger,
  textSmaller,
  textNormal,

  /// ⌘T: a new tab, with the ⌘K picker open (Z2 D6).
  newTab,

  /// ⌘W: close the tab shown (not with an unsaved edit, not the last).
  closeTab,

  /// ⇧⌘] (⌘}) and ⇧⌘[ (⌘{): the next and the previous tab, round.
  nextTab,
  previousTab,

  /// ⇧⌘T: the tab closed last, back.
  reopenTab,
}

/// The intent every desk shortcut sends: [command], and for a section switch
/// the [section]. [byControl] marks the Ctrl+letter family. It no longer gives
/// way to a text field's own Ctrl editing keys (A24 D1): the owner wants it in
/// a thread's field too (A28 D1), so ⌃A, ⌃D, ⌃J, ⌃M, ⌃P, ⌃R, ⌃S and ⌃Z switch
/// sections there and the rest (⌃E, ⌃K, ⌃F, ⌃B, ⌃N…) stay the field's.
@immutable
class DeskIntent extends Intent {
  const DeskIntent(
    this.command, {
    this.section,
    this.byControl = false,
    this.byLetter = false,
  });

  final DeskCommand command;
  final DeskSection? section;
  final bool byControl;

  /// Sent by a plain letter (Z7 D1): C does what ⌘N does, but in a text
  /// field it is a letter.
  final bool byLetter;

  /// Keys a text field uses itself: the list keys. Off while the focus is in
  /// an editable text field (A24 D1; the Ctrl+letter family left this list
  /// in A28 D1).
  bool get yieldsToText =>
      byLetter ||
      command == DeskCommand.edit ||
      command == DeskCommand.notDone ||
      command == DeskCommand.up ||
      command == DeskCommand.down ||
      command == DeskCommand.earlier ||
      command == DeskCommand.later ||
      command == DeskCommand.open ||
      command == DeskCommand.done ||
      command == DeskCommand.delete ||
      command == DeskCommand.nextReaction ||
      command == DeskCommand.previousReaction ||
      command == DeskCommand.undo ||
      command == DeskCommand.copyItem;

  @override
  bool operator ==(Object other) =>
      other is DeskIntent &&
      other.command == command &&
      other.section == section &&
      other.byControl == byControl &&
      other.byLetter == byLetter;

  @override
  int get hashCode => Object.hash(command, section, byControl, byLetter);
}

/// Where a shortcut stands in the menu bar and in the list of shortcuts.
enum DeskShortcutGroup {
  sections('Sekcje'),
  sectionsByControl('Sekcje: Ctrl + pierwsza litera'),
  section('W sekcji'),
  list('Lista'),
  answer('Odpowiedź agenta'),
  view('Widok'),
  tabs('Zakładki'),
  window('Okno');

  const DeskShortcutGroup(this.label);
  final String label;
}

/// One shortcut: its keys, what it sends and how it is named.
@immutable
class DeskShortcut {
  const DeskShortcut(
    this.activator,
    this.intent,
    this.label,
    this.group, {
    this.inMenu = true,
  });

  final SingleActivator activator;
  final DeskIntent intent;
  final String label;
  final DeskShortcutGroup group;

  /// Whether the menu bar lists it in its group. ⌘Z is not: Edycja's
  /// "Cofnij" already holds the key and does both (A29); nor is ⌘C, which
  /// is Edycja's "Kopiuj" (A33); nor the plain letters, which a menu would
  /// take from a text field (Z7 D1).
  final bool inMenu;

  /// The keys as macOS writes them in a menu: ⌃⌥⇧⌘ then the key.
  String get keys => describeKeys(activator);
}

/// The first letters of the sections, for the Ctrl+letter family (M2: "dodaj
/// jeszcze rodzinę skrótów ctrl+znak"): Dziś, Agenda, Sprawy, Zakupy,
/// Rozmowy, Jedzenie, Pinezki, Miejsca; Pliki by its L (P is Pinezki's; F5);
/// Wykresy; Finanse; Dziennik by its I (D is Dziś's, Z Zakupy's).
const Map<DeskSection, LogicalKeyboardKey> sectionLetters = {
  DeskSection.dzis: LogicalKeyboardKey.keyD,
  DeskSection.agenda: LogicalKeyboardKey.keyA,
  DeskSection.sprawy: LogicalKeyboardKey.keyS,
  DeskSection.zakupy: LogicalKeyboardKey.keyZ,
  DeskSection.rozmowy: LogicalKeyboardKey.keyR,
  DeskSection.jedzenie: LogicalKeyboardKey.keyJ,
  DeskSection.pinezki: LogicalKeyboardKey.keyP,
  DeskSection.miejsca: LogicalKeyboardKey.keyM,
  DeskSection.pliki: LogicalKeyboardKey.keyL,
  DeskSection.wykresy: LogicalKeyboardKey.keyW,
  DeskSection.finanse: LogicalKeyboardKey.keyF,
  DeskSection.dziennik: LogicalKeyboardKey.keyI,
};

const List<LogicalKeyboardKey> _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// Every shortcut of the desk, in the order of the menu bar and the list
/// (the table of the exploration's 06 §3, accepted in M2). No shortcut is
/// global: they work while desk-agent's window is the key window.
final List<DeskShortcut> deskShortcuts = [
  // Nine digits: the sections after the ninth, from Wykresy on, have
  // their letters only (⌘0 is the text's normal size).
  for (final s in DeskSection.values.take(_digits.length))
    DeskShortcut(
      SingleActivator(_digits[s.index], meta: true),
      DeskIntent(DeskCommand.section, section: s),
      s.label,
      DeskShortcutGroup.sections,
    ),
  for (final s in DeskSection.values)
    DeskShortcut(
      SingleActivator(sectionLetters[s]!, control: true),
      DeskIntent(DeskCommand.section, section: s, byControl: true),
      s.label,
      DeskShortcutGroup.sectionsByControl,
    ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyN, meta: true),
    DeskIntent(DeskCommand.newItem),
    'Nowe w sekcji',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyN, meta: true, shift: true),
    DeskIntent(DeskCommand.newOther),
    'Drugie nowe w sekcji (w sprawie: mini sprawa)',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyL, meta: true),
    DeskIntent(DeskCommand.focusField),
    'Do pola wpisywania (drugi raz: następne pole)',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(
      LogicalKeyboardKey.enter,
      meta: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.submit),
    'Zapisz formularz albo okno; na wierszu listy: otwórz w nowej zakładce',
    DeskShortcutGroup.section,
  ),
  // Not in the menu, which would take the key before the pages with their
  // own ⌘S (a file, a note, a pin).
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyS, meta: true, includeRepeats: false),
    DeskIntent(DeskCommand.save),
    'Zapisz zmiany (zadanie, plik, notatka, pinezka)',
    DeskShortcutGroup.section,
    inMenu: false,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyR, meta: true),
    DeskIntent(DeskCommand.refresh),
    'Odśwież',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyD, meta: true),
    DeskIntent(DeskCommand.favourite),
    'Ulubione: zapisz albo usuń folder, plik',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(
      LogicalKeyboardKey.backslash,
      meta: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.side),
    'Dziennik: panel obok (podgląd, materiał)',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(
      LogicalKeyboardKey.keyK,
      meta: true,
      shift: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.link),
    'Dziennik: wstaw link do notatki albo wpisu',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true),
    DeskIntent(DeskCommand.back),
    'Wstecz (poprzedni widok)',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.bracketRight, meta: true),
    DeskIntent(DeskCommand.forward),
    'Dalej (widok, z którego cofnięto)',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.escape),
    DeskIntent(DeskCommand.escape),
    'Zatrzymaj odpowiedź, zamknij komunikat albo wstecz',
    DeskShortcutGroup.section,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyC, includeRepeats: false),
    DeskIntent(DeskCommand.newItem, byLetter: true),
    'Nowe, jak ⌘N (w sprawie: nowe zadanie)',
    DeskShortcutGroup.list,
    inMenu: false,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyE, includeRepeats: false),
    DeskIntent(DeskCommand.edit),
    'Edytuj wiersz pod kursorem, a bez niego to, co otwarte',
    DeskShortcutGroup.list,
    inMenu: false,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyP, includeRepeats: false),
    DeskIntent(DeskCommand.notDone),
    'Pomiń, nie dziś albo odpuszczam: z powodem lub bez',
    DeskShortcutGroup.list,
    inMenu: false,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.arrowLeft),
    DeskIntent(DeskCommand.earlier),
    'Agenda, Dziennik: dzień albo tydzień wcześniej',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.arrowRight),
    DeskIntent(DeskCommand.later),
    'Agenda, Dziennik: dzień albo tydzień później',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.arrowUp),
    DeskIntent(DeskCommand.up),
    'Wiersz wyżej',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.arrowDown),
    DeskIntent(DeskCommand.down),
    'Wiersz niżej',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false),
    DeskIntent(DeskCommand.open),
    'Otwórz wiersz',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.space, includeRepeats: false),
    DeskIntent(DeskCommand.done),
    'Zrobione (z cofnięciem)',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(
      LogicalKeyboardKey.backspace,
      meta: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.delete),
    'Usuń wiersz (z cofnięciem)',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyZ, meta: true),
    DeskIntent(DeskCommand.undo),
    'Cofnij ostatnią akcję',
    DeskShortcutGroup.list,
    inMenu: false,
  ),
  const DeskShortcut(
    SingleActivator(
      LogicalKeyboardKey.keyC,
      meta: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.copyItem),
    'Kopiuj wiadomość pod kursorem',
    DeskShortcutGroup.list,
    inMenu: false,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.tab),
    DeskIntent(DeskCommand.nextReaction),
    'Pierwszy wiersz, potem następna reakcja wiersza',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.tab, shift: true),
    DeskIntent(DeskCommand.previousReaction),
    'Poprzednia reakcja wiersza',
    DeskShortcutGroup.list,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyC, meta: true, shift: true),
    DeskIntent(DeskCommand.copyAnswer),
    'Kopiuj ostatnią odpowiedź',
    DeskShortcutGroup.answer,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.equal, meta: true),
    DeskIntent(DeskCommand.textBigger),
    'Większy tekst',
    DeskShortcutGroup.view,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.minus, meta: true),
    DeskIntent(DeskCommand.textSmaller),
    'Mniejszy tekst',
    DeskShortcutGroup.view,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.digit0, meta: true),
    DeskIntent(DeskCommand.textNormal),
    'Zwykły rozmiar tekstu',
    DeskShortcutGroup.view,
  ),
  const DeskShortcut(
    // A held key opens one tab, closes one (Z2 D7).
    SingleActivator(
      LogicalKeyboardKey.keyT,
      meta: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.newTab),
    'Nowa zakładka',
    DeskShortcutGroup.tabs,
  ),
  const DeskShortcut(
    SingleActivator(
      LogicalKeyboardKey.keyW,
      meta: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.closeTab),
    'Zamknij zakładkę',
    DeskShortcutGroup.tabs,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.bracketRight, meta: true, shift: true),
    DeskIntent(DeskCommand.nextTab),
    'Następna zakładka',
    DeskShortcutGroup.tabs,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true, shift: true),
    DeskIntent(DeskCommand.previousTab),
    'Poprzednia zakładka',
    DeskShortcutGroup.tabs,
  ),
  const DeskShortcut(
    SingleActivator(
      LogicalKeyboardKey.keyT,
      meta: true,
      shift: true,
      includeRepeats: false,
    ),
    DeskIntent(DeskCommand.reopenTab),
    'Otwórz ostatnio zamkniętą zakładkę',
    DeskShortcutGroup.tabs,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.comma, meta: true),
    DeskIntent(DeskCommand.settings),
    'Ustawienia…',
    DeskShortcutGroup.window,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.keyK, meta: true),
    DeskIntent(DeskCommand.palette),
    'Szukaj: sekcja, akcja, sprawa, przepis, rozmowa',
    DeskShortcutGroup.window,
  ),
  const DeskShortcut(
    SingleActivator(LogicalKeyboardKey.slash, meta: true),
    DeskIntent(DeskCommand.shortcuts),
    'Skróty klawiszowe',
    DeskShortcutGroup.window,
  ),
];

/// Other keys for a shortcut of the table, not listed: ⌘+ typed with Shift
/// (⌘⇧=) and the keypad's + and − (A28 D2).
const Map<SingleActivator, DeskIntent> _aliases = {
  SingleActivator(LogicalKeyboardKey.equal, meta: true, shift: true):
      DeskIntent(DeskCommand.textBigger),
  SingleActivator(LogicalKeyboardKey.numpadAdd, meta: true): DeskIntent(
    DeskCommand.textBigger,
  ),
  SingleActivator(LogicalKeyboardKey.numpadSubtract, meta: true): DeskIntent(
    DeskCommand.textSmaller,
  ),
  // ⌘} and ⌘{ as a layout may send them: the shifted key's own character.
  SingleActivator(LogicalKeyboardKey.braceRight, meta: true, shift: true):
      DeskIntent(DeskCommand.nextTab),
  SingleActivator(LogicalKeyboardKey.braceLeft, meta: true, shift: true):
      DeskIntent(DeskCommand.previousTab),
  SingleActivator(LogicalKeyboardKey.braceRight, meta: true): DeskIntent(
    DeskCommand.nextTab,
  ),
  SingleActivator(LogicalKeyboardKey.braceLeft, meta: true): DeskIntent(
    DeskCommand.previousTab,
  ),
};

/// The window's key bindings: every shortcut of [deskShortcuts], and the
/// aliases.
Map<ShortcutActivator, Intent> get deskKeyBindings => {
  for (final s in deskShortcuts) s.activator: s.intent,
  ..._aliases,
};

/// The shortcut that sends [intent], for a menu item or a tooltip.
DeskShortcut shortcutFor(DeskIntent intent) =>
    deskShortcuts.firstWhere((s) => s.intent == intent);

/// macOS's way of writing a key combination: ⌃⌥⇧⌘, then the key.
String describeKeys(SingleActivator a) {
  final b = StringBuffer();
  if (a.control) b.write('⌃');
  if (a.alt) b.write('⌥');
  if (a.shift) b.write('⇧');
  if (a.meta) b.write('⌘');
  b.write(_keyName(a.trigger));
  return b.toString();
}

String _keyName(LogicalKeyboardKey k) {
  if (k == LogicalKeyboardKey.escape) return 'Esc';
  if (k == LogicalKeyboardKey.tab) return 'Tab';
  if (k == LogicalKeyboardKey.arrowUp) return '↑';
  if (k == LogicalKeyboardKey.arrowDown) return '↓';
  if (k == LogicalKeyboardKey.enter) return '↩';
  if (k == LogicalKeyboardKey.space) return 'Spacja';
  if (k == LogicalKeyboardKey.backspace) return '⌫';
  if (k == LogicalKeyboardKey.bracketLeft) return '[';
  if (k == LogicalKeyboardKey.bracketRight) return ']';
  if (k == LogicalKeyboardKey.comma) return ',';
  if (k == LogicalKeyboardKey.slash) return '/';
  if (k == LogicalKeyboardKey.equal) return '+';
  if (k == LogicalKeyboardKey.minus) return '−';
  return k.keyLabel.toUpperCase();
}
