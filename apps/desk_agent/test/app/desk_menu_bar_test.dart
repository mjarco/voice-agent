import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/app/desk_menu_bar.dart';
import 'package:desk_agent/core/shortcuts/desk_shortcuts.dart';

/// Every leaf item of [items], with the path of menus above it.
List<(String, PlatformMenuItem)> leaves(
  List<PlatformMenuItem> items, [
  String path = '',
]) => [
  for (final i in items)
    if (i is PlatformMenu)
      ...leaves(i.menus, '$path/${i.label}')
    else if (i is PlatformMenuItemGroup)
      ...leaves(i.members, path)
    else
      (path, i),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the menu bar lists every shortcut once, with its keys (A24 D2)', () {
    final sent = <DeskIntent>[];
    final menus = deskMenus(sent.add);
    expect(
      [for (final m in menus) (m as PlatformMenu).label],
      [
        'desk-agent',
        'Edycja',
        'Sekcja',
        'Idź',
        'Zakładki',
        'Lista',
        'Widok',
        'Okno',
        'Pomoc',
      ],
    );
    final items = leaves(menus);
    for (final s in deskShortcuts) {
      // A menu would take a plain letter from a text field (Z7 D1).
      // It would take ⌘S from the pages with their own (Z8 D3).
      if (s.intent.byLetter ||
          s.intent.command == DeskCommand.edit ||
          s.intent.command == DeskCommand.notDone ||
          s.intent.command == DeskCommand.save) {
        expect(items.where((e) => e.$2.shortcut == s.activator), isEmpty);
        continue;
      }
      final found = items.where((e) => e.$2.shortcut == s.activator).toList();
      expect(found, hasLength(1), reason: s.keys);
      // ⌘Z is Edycja's Cofnij, which does the desk's undo outside a text
      // field (A29); ⌘C its Kopiuj, which copies the message under the
      // cursor when no text is selected (A33).
      expect(
        found.single.$2.label,
        s.inMenu
            ? s.label
            : s.intent.command == DeskCommand.copyItem
            ? 'Kopiuj'
            : 'Cofnij',
      );
      // A click sends what the key sends.
      found.single.$2.onSelected!();
      expect(sent.last, s.intent);
    }
    final paths = {for (final e in items) e.$2.label: e.$1};
    expect(paths['Ustawienia…'], '/desk-agent');
    expect(paths['Sprawy'], anyOf('/Idź', '/Idź/Ctrl + pierwsza litera'));
    expect(paths['Skróty klawiszowe'], '/Pomoc');
    expect(paths['Szukaj: sekcja, akcja, sprawa, przepis, rozmowa'], '/Idź');
    expect(paths['Kopiuj ostatnią odpowiedź'], '/Edycja');
    expect(paths['Większy tekst'], '/Widok');
  });

  test('the menus serialise for macOS, stock items included', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final delegate = DefaultPlatformMenuDelegate(
      channel: const MethodChannel('test/menu'),
    );
    var id = 0;
    final out = [
      for (final m in deskMenus((_) => null))
        ...m.toChannelRepresentation(delegate, getId: (_) => ++id),
    ];
    expect(out, hasLength(9));
    expect(out.first['label'], 'desk-agent');
  });
}
