import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/core/text_size.dart';
import 'package:desk_agent/core/desk_messenger.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/page_keys.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/today/today_screen.dart';
import 'package:desk_agent/main.dart';

import 'keys.dart';

/// The keyboard model of A29 (docs/explorations/2026-11/27-pa-macos-app/
/// drafts/09-keyboard-first.md §2).

Future<ProviderContainer> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1180, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Pushes [page] beside the rail, as a section opens a page.
Future<void> open(WidgetTester tester, Widget page) async {
  Navigator.of(
    tester.element(find.byType(TodayScreen)),
  ).push(MaterialPageRoute<void>(builder: (_) => page));
  await tester.pumpAndSettle();
}

/// The key of the text field that has the cursor.
Key? fieldWithCursor() {
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null) return null;
  return c.findAncestorWidgetOfExactType<TextField>()?.key;
}

void main() {
  testWidgets('Tab never walks the rail (M11: "dwa elementy z kalendarza")', (
    tester,
  ) async {
    await pumpApp(tester);
    for (var i = 0; i < 6; i++) {
      await press(tester, LogicalKeyboardKey.tab);
      final c = FocusManager.instance.primaryFocus?.context;
      expect(
        c?.findAncestorWidgetOfExactType<NavigationRail>(),
        isNull,
        reason: 'Tab $i',
      );
    }
  });

  testWidgets('⌘L goes round the fields of a page that wired nothing; Esc '
      'leaves the field', (tester) async {
    await pumpApp(tester);
    await open(
      tester,
      Scaffold(
        body: Column(
          children: const [
            TextField(key: Key('first')),
            Row(
              children: [
                Expanded(child: TextField(key: Key('second'))),
                Expanded(child: TextField(key: Key('third'))),
              ],
            ),
          ],
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('first'));
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('second'));
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('third'));
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('first'));
    await press(tester, LogicalKeyboardKey.escape);
    expect(fieldWithCursor(), isNull);
  });

  testWidgets('⌘L goes first to the field the view names, then on', (
    tester,
  ) async {
    await pumpApp(tester);
    final own = FocusNode();
    addTearDown(own.dispose);
    await open(
      tester,
      ShortcutScope(
        onFocusField: own.requestFocus,
        child: Scaffold(
          body: Column(
            children: [
              const TextField(key: Key('top')),
              TextField(key: const Key('own'), focusNode: own),
            ],
          ),
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('own'));
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('top'));
  });

  testWidgets('⌘↩ saves the form the cursor is in, and only then', (
    tester,
  ) async {
    await pumpApp(tester);
    var saved = 0;
    await open(
      tester,
      SubmitScope(
        onSubmit: () => saved++,
        child: const Scaffold(body: TextField(key: Key('name'))),
      ),
    );
    await press(tester, LogicalKeyboardKey.enter, meta: true);
    expect(saved, 0);
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    await press(tester, LogicalKeyboardKey.enter, meta: true);
    expect(saved, 1);
  });

  testWidgets('in a dialog ⌘L goes round its fields and ⌘↩ presses its '
      'default button', (tester) async {
    final container = await pumpApp(tester);
    var saved = 0;
    showDialog<void>(
      context: container.read(rootNavigatorKeyProvider).currentContext!,
      builder: (context) => AlertDialog(
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(key: Key('d1')),
            TextField(key: Key('d2')),
          ],
        ),
        actions: [
          TextButton(onPressed: () {}, child: const Text('Anuluj')),
          FilledButton(onPressed: () => saved++, child: const Text('Zapisz')),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('d1'));
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(fieldWithCursor(), const Key('d2'));
    await press(tester, LogicalKeyboardKey.enter, meta: true);
    expect(saved, 1);
  });

  testWidgets('⌘Z presses the "Cofnij" of the message shown, once; in a '
      'text field it stays the field\'s', (tester) async {
    final container = await pumpApp(tester);
    var undone = 0;
    container
        .read(scaffoldMessengerKeyProvider)
        .currentState!
        .showSnackBar(
          SnackBar(
            content: const Text('Zrobione: test'),
            duration: const Duration(minutes: 1),
            action: SnackBarAction(label: 'Cofnij', onPressed: () => undone++),
          ),
        );
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyZ, meta: true);
    expect(undone, 1);
    expect(find.text('Zrobione: test'), findsNothing);
    await press(tester, LogicalKeyboardKey.keyZ, meta: true);
    expect(undone, 1);

    container
        .read(scaffoldMessengerKeyProvider)
        .currentState!
        .showSnackBar(
          SnackBar(
            content: const Text('Zrobione: drugie'),
            duration: const Duration(minutes: 1),
            action: SnackBarAction(label: 'Cofnij', onPressed: () => undone++),
          ),
        );
    await open(tester, const Scaffold(body: TextField(key: Key('f'))));
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    await press(tester, LogicalKeyboardKey.keyZ, meta: true);
    expect(undone, 1);
  });

  testWidgets('⌘/ opens with the keys of the view ("Tutaj") and scrolls '
      'with the arrows, PageDown and End', (tester) async {
    await pumpApp(tester);
    // A window too short for the two columns (F10), so the list scrolls.
    tester.view.physicalSize = const Size(1180, 560);
    await tester.pumpAndSettle();
    await open(
      tester,
      ShortcutScope(
        onNew: () {},
        newLabel: 'Nowa rzecz',
        child: const Scaffold(body: TextField()),
      ),
    );
    await press(tester, LogicalKeyboardKey.slash, meta: true);
    expect(find.byType(ShortcutList), findsOneWidget);
    expect(find.text('Tutaj'), findsOneWidget);
    expect(find.text('Nowa rzecz'), findsOneWidget);
    expect(find.text('Do pola; drugi raz: następne pole'), findsOneWidget);
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(const Key('shortcut-list-scroll')),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    expect(position().pixels, 0);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(position().pixels, greaterThan(0));
    await press(tester, LogicalKeyboardKey.end);
    expect(position().pixels, position().maxScrollExtent);
    await press(tester, LogicalKeyboardKey.home);
    expect(position().pixels, 0);
  });

  testWidgets('the ring marks the button the keyboard is on, not a text '
      'field', (tester) async {
    await pumpApp(tester);
    Widget row(int i) => KeyRow(
      index: i,
      id: 'r$i',
      child: Row(
        children: [
          Text('wiersz $i'),
          TextButton(onPressed: () {}, child: Text('a$i')),
        ],
      ),
    );
    await open(
      tester,
      ShortcutScope(
        child: Scaffold(
          body: Column(children: [const TextField(), row(0), row(1)]),
        ),
      ),
    );
    expect(find.byKey(const Key('focus-ring')), findsNothing);
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.tab);
    expect(find.byKey(const Key('focus-ring')), findsOneWidget);
    final ring = tester.getRect(find.byKey(const Key('focus-ring')));
    final button = tester.getRect(find.widgetWithText(TextButton, 'a0'));
    expect(ring.contains(button.center), isTrue);
    await press(tester, LogicalKeyboardKey.keyL, meta: true);
    expect(find.byKey(const Key('focus-ring')), findsNothing);
  });

  testWidgets('Esc closes the message first and only then leaves the page; '
      'every message has a ✕ (Z3 D3)', (tester) async {
    final container = await pumpApp(tester);
    await open(tester, const Scaffold(body: Text('strona')));
    void show(String text) => container
        .read(scaffoldMessengerKeyProvider)
        .currentState!
        .showSnackBar(
          SnackBar(
            content: Text(text),
            action: SnackBarAction(label: 'Cofnij', onPressed: () {}),
          ),
        );

    show('Zrobione: test');
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Zrobione: test'), findsNothing);
    expect(find.text('strona'), findsOneWidget);

    show('Zrobione: drugie');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Zrobione: drugie'), findsNothing);

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('strona'), findsNothing);
  });

  testWidgets('a message is one line in the bottom right corner, as wide as '
      'its text and buttons, and takes no click beside it (Z7 D3)', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    var clicks = 0;
    await open(
      tester,
      Scaffold(
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => clicks++,
          child: const SizedBox.expand(),
        ),
      ),
    );
    void show(String text) => container
        .read(scaffoldMessengerKeyProvider)
        .currentState!
        .showSnackBar(
          SnackBar(
            content: Text(text),
            action: SnackBarAction(label: 'Cofnij', onPressed: () {}),
          ),
        );
    show('Zrobione: test');
    await tester.pumpAndSettle();
    final window = tester.view.physicalSize;
    final close = tester.getRect(find.byKey(const Key('message-close')));
    final text = tester.getRect(find.text('Zrobione: test'));
    expect(window.width - close.right, inInclusiveRange(5, 8));
    expect(window.height - close.bottom, inInclusiveRange(5, 8));
    expect(close.height, lessThanOrEqualTo(28));
    // The test font is a square per letter: 14 of 12 px, and the buttons.
    expect(close.right - text.left, lessThan(300));

    // Left of the line, at its height: the click is the page's.
    await tester.tapAt(Offset(text.left - 60, text.center.dy));
    await tester.pumpAndSettle();
    expect(clicks, 1);
    // On the line it is the message's.
    await tester.tapAt(text.center);
    await tester.pumpAndSettle();
    expect(clicks, 1);
    await tester.tap(find.byKey(const Key('message-close')));
    await tester.pumpAndSettle();
    expect(find.text('Zrobione: test'), findsNothing);

    // A long one stays one line inside the window.
    final long = 'Nie zapisano: ${'bardzo długi powód ' * 20}';
    show(long);
    await tester.pumpAndSettle();
    final cut = tester.getRect(find.text(long));
    expect(cut.left, greaterThanOrEqualTo(5));
    expect(cut.height, lessThan(20));
    expect(find.text('Cofnij').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a message stands above a field at the bottom of the window '
      '(Z7 D3)', (tester) async {
    final container = await pumpApp(tester);
    await open(
      tester,
      const Scaffold(
        body: Column(
          children: [
            Expanded(child: SizedBox()),
            AboveMessages(
              child: SizedBox(key: Key('bottom'), height: 70, width: 900),
            ),
          ],
        ),
      ),
    );
    container
        .read(scaffoldMessengerKeyProvider)
        .currentState!
        .showSnackBar(const SnackBar(content: Text('Skopiowano')));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const Key('message-close'))).bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(const Key('bottom'))).top),
    );
  });

  testWidgets('with two tabs open a message shows once and ✕ closes it '
      '(Z7 D3)', (tester) async {
    final container = await pumpApp(tester);
    container.read(deskTabsProvider).open();
    await tester.pumpAndSettle();
    container
        .read(scaffoldMessengerKeyProvider)
        .currentState!
        .showSnackBar(const SnackBar(content: Text('Skopiowano')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Skopiowano').hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const Key('message-close')).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Skopiowano'), findsNothing);
  });

  testWidgets('a message follows the page: up over a field, down when it goes, '
      'wider with ⌘+, and Cofnij runs once (Z7 D6)', (tester) async {
    final container = await pumpApp(tester);
    final messenger = container.read(scaffoldMessengerKeyProvider).currentState!;
    var undone = 0;
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Zrobione: test'),
        action: SnackBarAction(label: 'Cofnij', onPressed: () => undone++),
      ),
    );
    await tester.pumpAndSettle();
    Rect close() => tester.getRect(
      find.byKey(const Key('message-close')).hitTestable(),
    );
    final low = close().bottom;
    await open(
      tester,
      const Scaffold(
        body: Column(
          children: [
            Expanded(child: SizedBox()),
            AboveMessages(
              child: SizedBox(key: Key('bottom'), height: 70, width: 900),
            ),
          ],
        ),
      ),
    );
    expect(
      close().bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(const Key('bottom'))).top),
    );
    Navigator.of(tester.element(find.byKey(const Key('bottom')))).pop();
    await tester.pumpAndSettle();
    expect(close().bottom, low);

    // The left end of a line grown with the text still takes its click.
    container.read(textSizeProvider.notifier).grow();
    await tester.pumpAndSettle();
    final text = tester.getRect(find.text('Zrobione: test'));
    expect(
      find.text('Zrobione: test').hitTestable(at: Alignment.centerLeft),
      findsOneWidget,
    );
    expect(text.right, lessThan(close().left));

    await press(tester, LogicalKeyboardKey.keyZ, meta: true);
    await press(tester, LogicalKeyboardKey.keyZ, meta: true);
    expect(undone, 1);
    expect(find.text('Zrobione: test'), findsNothing);
  });

  testWidgets('a message that need not stay goes by itself; Esc closes one '
      'that does (Z7 D6)', (tester) async {
    final container = await pumpApp(tester);
    final messenger = container.read(scaffoldMessengerKeyProvider).currentState!;
    final action = SnackBarAction(label: 'Pinezki', onPressed: () {});
    messenger.showSnackBar(
      SnackBar(content: const Text('sama'), persist: false, action: action),
    );
    await tester.pumpAndSettle();
    expect(find.text('sama'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('sama'), findsNothing);

    messenger.showSnackBar(
      SnackBar(content: const Text('zostaje'), action: action),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.text('zostaje'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('zostaje'), findsNothing);
  });

  testWidgets('C and E do nothing under a dialog nor with ⌘ (Z7 D1)', (
    tester,
  ) async {
    await pumpApp(tester);
    final did = <String>[];
    await open(
      tester,
      ShortcutScope(
        onNew: () => did.add('new'),
        onEdit: () => did.add('edit'),
        child: const Scaffold(body: Text('strona')),
      ),
    );
    await press(tester, LogicalKeyboardKey.keyE, meta: true);
    expect(did, isEmpty);
    showDialog<void>(
      context: tester.element(find.text('strona')),
      builder: (_) => const AlertDialog(title: Text('okno')),
    ).ignore();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyC);
    await press(tester, LogicalKeyboardKey.keyE);
    expect(did, isEmpty);
  });
}
