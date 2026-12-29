import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/before_quit.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/journal/journal_screen.dart';
import 'package:desk_agent/features/journal/journal_week.dart';

const _w53 = 'matters/dziennik/2026/2026-W53.md';
const _w52 = 'matters/dziennik/2026/2026-W52.md';
const _title = '# Dziennik, tydzień 53 (28 grudnia – 3 stycznia)';
const _draft = 'journal_draft:http://host/api/v1|2026-12-28';

/// The files, away while [offline].
class _Files extends FakeFilesRepository {
  _Files({super.files});
  bool offline = false;

  /// A write reaches PA, its answer does not come back.
  bool loseAnswer = false;
  Completer<void>? holdRead;

  @override
  Future<FileContent> read(String path, {String? ifNoneMatch}) async {
    await holdRead?.future;
    return super.read(path, ifNoneMatch: ifNoneMatch);
  }

  void _reach() {
    if (offline) throw const FilesUnavailableException('brak sieci');
  }

  // As PA: a file needs its folder.
  @override
  Future<WrittenFile> create(String path, List<int> bytes) async {
    _reach();
    await list(parentTreePath(path));
    return super.create(path, bytes);
  }

  @override
  Future<WrittenFile> replace(
    String path,
    List<int> bytes, {
    required String etag,
  }) async {
    _reach();
    final w = await super.replace(path, bytes, etag: etag);
    if (loseAnswer) throw const FilesUnavailableException('brak sieci');
    return w;
  }
}

class InMemoryTokenStore implements TokenStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String value) async {}
  @override
  Future<void> delete() async {}
}

void main() {
  late DateTime now;
  setUp(() => now = DateTime(2026, 12, 29, 20, 15));

  Future<ProviderContainer> pump(
    WidgetTester t,
    FakeFilesRepository repo, {
    Map<String, Object> prefs = const {},
  }) async {
    t.view.physicalSize = const Size(1300, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({
      'pa_api_base_url': 'http://host/api/v1',
      ...prefs,
    });
    final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(),
      tokenStore: InMemoryTokenStore(),
    );
    final container = ProviderContainer(
      overrides: [
        deskConfigServiceProvider.overrideWithValue(service),
        filesRepositoryProvider.overrideWithValue(repo),
        journalClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: JournalScreen())),
      ),
    );
    await t.pumpAndSettle();
    return container;
  }

  TextEditingController field(WidgetTester t) =>
      t.widget<TextField>(find.byKey(const Key('journal-editor'))).controller!;
  String state(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('journal-state'))).data!;

  /// Types at the caret, as a keyboard does.
  Future<void> type(WidgetTester t, String s) async {
    final c = field(t);
    final at = c.selection.baseOffset;
    t.testTextInput.updateEditingValue(
      TextEditingValue(
        text: c.text.replaceRange(at, at, s),
        selection: TextSelection.collapsed(offset: at + s.length),
      ),
    );
    await t.pump();
  }

  Future<void> saved(WidgetTester t) async {
    await t.pump(JournalWeek.saveAfter);
    await t.pumpAndSettle();
  }

  testWidgets('the first entry: written under today, saved by itself, with '
      'the folders made', (t) async {
    final repo = _Files();
    await pump(t, repo);
    expect(field(t).text, '$_title\n\n## wtorek, 29 grudnia\n\n');
    await saved(t);
    expect(repo.textOf(_w53), isNull, reason: 'nothing written, no file');

    await type(t, 'Był hydraulik.');
    expect(state(t), 'Zapisuję…');
    await saved(t);
    expect(
      repo.textOf(_w53),
      '$_title\n\n## wtorek, 29 grudnia\n\nBył hydraulik.\n',
    );
    expect(state(t), 'Zapisano');

    await type(t, ' Kran działa.');
    await saved(t);
    expect(repo.textOf(_w53), contains('Był hydraulik. Kran działa.'));
    expect((await SharedPreferences.getInstance()).getString(_draft), isNull);
  });

  testWidgets('yesterday by its button; a day ahead is off', (t) async {
    final repo = _Files(
      files: {_w53: '$_title\n\n## wtorek, 29 grudnia\n\nb\n'},
    );
    await pump(t, repo);
    await t.tap(find.byKey(const Key('journal-day-0')));
    await t.pumpAndSettle();
    await type(t, 'a');
    await saved(t);
    expect(
      repo.textOf(_w53),
      '$_title\n\n## poniedziałek, 28 grudnia\n\na\n\n## wtorek, 29 grudnia\n\nb\n',
    );
    expect(find.text('pn 28 •'), findsOneWidget);
    expect(
      t.widget<TextButton>(find.byKey(const Key('journal-day-2'))).onPressed,
      isNull,
    );
  });

  testWidgets('earlier weeks and back; no week ahead', (t) async {
    final repo = _Files(
      files: {_w52: '## wtorek, 22 grudnia\n\nWigilia blisko.\n'},
    );
    final c = await pump(t, repo);
    void step(int d) =>
        c.read(shortcutTargetsProvider).resolve((s) => s.scope.onStep)!(d);
    step(1);
    await t.pumpAndSettle();
    expect(find.text('Tydzień 53 · 28 grudnia – 3 stycznia'), findsOneWidget);
    step(-1);
    await t.pumpAndSettle();
    expect(find.text('Tydzień 52 · 21 – 27 grudnia'), findsOneWidget);
    expect(field(t).text, startsWith('## wtorek, 22 grudnia'));
    expect(
      t
          .widget<TextField>(find.byKey(const Key('journal-editor')))
          .focusNode!
          .hasFocus,
      isFalse,
    );
    step(-1);
    await t.pumpAndSettle();
    expect(
      find.textContaining('Nic nie zapisano w tym tygodniu'),
      findsOneWidget,
    );
    await t.tap(find.byKey(const Key('journal-this-week')));
    await t.pumpAndSettle();
    expect(find.text('Tydzień 53 · 28 grudnia – 3 stycznia'), findsOneWidget);
    expect(repo.textOf(_w52), '## wtorek, 22 grudnia\n\nWigilia blisko.\n');
  });

  testWidgets('written elsewhere meanwhile: nothing is overwritten', (t) async {
    final repo = _Files(
      files: {_w53: '$_title\n\n## wtorek, 29 grudnia\n\nstare\n'},
    );
    await pump(t, repo);
    repo.put(
      _w53,
      utf8.encode('$_title\n\n## wtorek, 29 grudnia\n\nz telefonu\n'),
    );
    await type(t, ' i moje');
    await saved(t);
    expect(find.byKey(const Key('journal-conflict')), findsOneWidget);
    expect(repo.textOf(_w53), contains('z telefonu'));
    await t.tap(find.byKey(const Key('journal-conflict-copy')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('journal-conflict')), findsNothing);
    expect(field(t).text, contains('z telefonu'));
    expect(
      repo.textOf('matters/dziennik/2026/2026-W53 (kopia).md'),
      contains('stare i moje'),
    );
    await type(t, ', dalej');
    await saved(t);
    expect(repo.textOf(_w53), contains('z telefonu, dalej'));
  });

  testWidgets('an entry from elsewhere is read when nothing waits here', (
    t,
  ) async {
    final repo = _Files(
      files: {_w53: '$_title\n\n## wtorek, 29 grudnia\n\nraz\n'},
    );
    final c = await pump(t, repo);
    repo.put(
      _w53,
      utf8.encode('$_title\n\n## wtorek, 29 grudnia\n\nraz dwa\n'),
    );
    c.read(shortcutTargetsProvider).resolve((s) => s.scope.onRefresh)!();
    await t.pumpAndSettle();
    expect(field(t).text, contains('raz dwa'));
  });

  testWidgets('the section left before the save: it is saved all the same', (
    t,
  ) async {
    final repo = _Files();
    final c = await pump(t, repo);
    await type(t, 'w biegu');
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const SizedBox()),
    );
    await saved(t);
    expect(repo.textOf(_w53), contains('w biegu'));
  });

  testWidgets('no network: kept, and saved when it is back', (t) async {
    final repo = _Files(
      files: {_w53: '$_title\n\n## wtorek, 29 grudnia\n\nraz\n'},
    );
    await pump(t, repo);
    repo.offline = true;
    await type(t, ' dwa');
    await saved(t);
    expect(state(t), startsWith('Nie zapisano'));
    expect(
      (await SharedPreferences.getInstance()).getString(_draft),
      contains('raz dwa'),
    );
    repo.offline = false;
    await t.pump(const Duration(seconds: 15));
    await t.pumpAndSettle();
    expect(repo.textOf(_w53), contains('raz dwa'));
    expect(state(t), 'Zapisano');
  });

  testWidgets('quit before the save: the text comes back and is saved', (
    t,
  ) async {
    const file = '$_title\n\n## wtorek, 29 grudnia\n\nraz\n';
    final repo = _Files(files: {_w53: file});
    await pump(
      t,
      repo,
      prefs: {
        _draft: jsonEncode({'text': '${file}dwa', 'etag': repo.etagOf(_w53)}),
      },
    );
    expect(field(t).text, contains('dwa'));
    await saved(t);
    expect(repo.textOf(_w53), '${file}dwa\n');
  });

  testWidgets('a draft already saved starts no conflict', (t) async {
    const file = '$_title\n\n## wtorek, 29 grudnia\n\nraz\n';
    final repo = _Files(files: {_w53: file});
    await pump(
      t,
      repo,
      prefs: {
        _draft: jsonEncode({'text': file.trimRight(), 'etag': '"old"'}),
      },
    );
    await type(t, ' dwa');
    await saved(t);
    expect(find.byKey(const Key('journal-conflict')), findsNothing);
    expect(repo.textOf(_w53), contains('raz dwa'));
  });

  testWidgets('over midnight the new day has its heading; ⌘S saves at once', (
    t,
  ) async {
    final repo = _Files();
    await pump(t, repo);
    now = DateTime(2026, 12, 30, 0, 0, 1);
    await t.pump(const Duration(hours: 3, minutes: 45, seconds: 1));
    await t.pumpAndSettle();
    expect(field(t).text, contains('## środa, 30 grudnia'));
    await type(t, 'po północy');
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump();
    expect(repo.textOf(_w53), endsWith('## środa, 30 grudnia\n\npo północy\n'));
    await t.pumpAndSettle();
  });

  testWidgets('back on the page: the caret is at the end of today', (t) async {
    final repo = _Files(
      files: {_w53: '$_title\n\n## wtorek, 29 grudnia\n\nraz\n'},
    );
    final c = await pump(t, repo);
    await type(t, ' dwa');
    await saved(t);
    field(t).selection = const TextSelection.collapsed(offset: 3);
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const SizedBox()),
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: JournalScreen())),
      ),
    );
    await t.pumpAndSettle();
    final text = field(t).text;
    expect(
      text.substring(0, field(t).selection.baseOffset),
      endsWith('raz dwa'),
    );
    await type(t, ' trzy');
    expect(field(t).text, contains('raz dwa trzy'));
    await saved(t);
  });

  const file = '$_title\n\n## wtorek, 29 grudnia\n\nraz\n';

  Future<void> undo(WidgetTester t) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
  }

  testWidgets('undo stays in its week', (t) async {
    final repo = _Files(files: {_w53: file, _w52: 'stary tydzień\n'});
    await pump(t, repo);
    await t.tap(find.byKey(const Key('journal-earlier')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('journal-this-week')));
    await t.pumpAndSettle();
    await type(t, ' dwa');
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('journal-earlier')));
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.byKey(const Key('journal-editor')));
    await t.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 4; i++) {
      await undo(t);
    }
    await saved(t);
    expect(repo.textOf(_w52), 'stary tydzień\n');
    expect(repo.textOf(_w53), contains('raz dwa'));
  });

  testWidgets('undo does not go back past a file read anew', (t) async {
    final repo = _Files(files: {_w53: file});
    final c = await pump(t, repo);
    await type(t, ' dwa');
    await saved(t);
    repo.put(
      _w53,
      utf8.encode('$_title\n\n## wtorek, 29 grudnia\n\nraz dwa\nz telefonu\n'),
    );
    c.read(shortcutTargetsProvider).resolve((s) => s.scope.onRefresh)!();
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    for (var i = 0; i < 4; i++) {
      await undo(t);
    }
    await saved(t);
    expect(repo.textOf(_w53), contains('z telefonu'));
    // The focus is still here, the caret after what came.
    await type(t, '!');
    await saved(t);
    expect(repo.textOf(_w53), contains('z telefonu!'));
  });

  testWidgets('a slow read does not take the caret away', (t) async {
    final repo = _Files(files: {_w53: file});
    final c = await pump(t, repo);
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const SizedBox()),
    );
    repo.holdRead = Completer();
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: JournalScreen())),
      ),
    );
    await t.pump();
    await t.pump();
    await t.tap(find.byKey(const Key('journal-day-0')));
    await t.pump();
    await type(t, 'ABC');
    repo.holdRead!.complete();
    repo.holdRead = null;
    await t.pump();
    await type(t, 'DEF');
    await saved(t);
    expect(repo.textOf(_w53), contains('28 grudnia\n\nABCDEF\n'));
  });

  testWidgets('a file deleted elsewhere is written anew', (t) async {
    final repo = _Files(files: {_w53: file});
    await pump(t, repo);
    await repo.delete(_w53, etag: repo.etagOf(_w53)!);
    await type(t, ' dwa');
    await saved(t);
    expect(repo.textOf(_w53), contains('raz dwa'));
    expect(state(t), 'Zapisano');
  });

  testWidgets('a week left unsaved is saved when the next one opens; one that '
      'cannot be is named', (t) async {
    final repo = _Files(files: {_w52: 'stary\n', _w53: file});
    String kept(String etag) =>
        jsonEncode({'text': 'stary, nowy', 'etag': etag});
    const key = 'journal_draft:http://host/api/v1|2026-12-21';
    await pump(t, repo, prefs: {key: kept(repo.etagOf(_w52)!)});
    await saved(t);
    expect(repo.textOf(_w52), 'stary, nowy\n');
    expect(find.byKey(const Key('journal-unsaved')), findsNothing);

    await t.pumpWidget(const SizedBox());
    final other = _Files(files: {_w52: 'z telefonu\n', _w53: file});
    await pump(t, other, prefs: {key: kept('"old"')});
    await saved(t);
    expect(find.textContaining('Tydzień 52 nie jest zapisany'), findsOneWidget);
    await t.tap(find.byKey(const Key('journal-unsaved')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('journal-conflict')), findsOneWidget);
    expect(other.textOf(_w52), 'z telefonu\n');
  });

  testWidgets('writing without a pause is kept and saved', (t) async {
    final repo = _Files(files: {_w53: file});
    final c = await pump(t, repo);
    for (var i = 0; i < 30; i++) {
      await type(t, 'a');
      await t.pump(const Duration(milliseconds: 150));
    }
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_draft), contains('aaaaa'));
    await type(t, 'KONIEC');
    await c.read(beforeQuitProvider).run();
    expect(prefs.getString(_draft), contains('KONIEC'));
    for (var i = 0; i < 180; i++) {
      await type(t, 'b');
      await t.pump(const Duration(milliseconds: 150));
    }
    expect(repo.textOf(_w53), contains('KONIECbbb'));
    await saved(t);
  });

  testWidgets('text deleted before the save does not come back', (t) async {
    final repo = _Files(files: {_w53: file});
    await pump(t, repo);
    final before = field(t).value;
    await type(t, ' SEKRET');
    await t.pump(const Duration(milliseconds: 300));
    t.testTextInput.updateEditingValue(before);
    await t.pump();
    await saved(t);
    expect((await SharedPreferences.getInstance()).getString(_draft), isNull);
    expect(state(t), 'Zapisano');
  });

  testWidgets('a save whose answer is lost is no conflict', (t) async {
    final repo = _Files(files: {_w53: file});
    await pump(t, repo);
    repo.loseAnswer = true;
    await type(t, ' dwa');
    await saved(t);
    expect(state(t), startsWith('Nie zapisano'));
    repo.loseAnswer = false;
    await type(t, ' trzy');
    await saved(t);
    await saved(t);
    expect(find.byKey(const Key('journal-conflict')), findsNothing);
    expect(repo.textOf(_w53), contains('raz dwa trzy'));
    expect(state(t), 'Zapisano');
  });

  testWidgets('an entry read above the caret leaves it at its words', (
    t,
  ) async {
    final repo = _Files(files: {_w53: file});
    final c = await pump(t, repo);
    field(t).selection = TextSelection.collapsed(
      offset: file.indexOf('raz') + 1,
    );
    await t.pump();
    repo.put(
      _w53,
      utf8.encode(
        file.replaceFirst(
          '## wt',
          '## poniedziałek, 28 grudnia\n\nz telefonu\n\n## wt',
        ),
      ),
    );
    c.read(shortcutTargetsProvider).resolve((s) => s.scope.onRefresh)!();
    await t.pumpAndSettle();
    await type(t, 'X');
    expect(field(t).text, contains('rXaz'));
    await saved(t);
  });

  testWidgets('who writes over midnight is left there', (t) async {
    final repo = _Files();
    now = DateTime(2026, 12, 29, 23, 59, 58);
    await pump(t, repo);
    await type(t, 'pół zd');
    now = DateTime(2026, 12, 30, 0, 0, 1);
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    await type(t, 'ania');
    expect(field(t).text, contains('pół zdania\n\n## środa, 30 grudnia'));
    await saved(t);
  });

  testWidgets('a file that is not UTF-8 is not opened for writing', (t) async {
    final repo = _Files()..put(_w53, [0x61, 0xff, 0x62]);
    await pump(t, repo);
    expect(find.byKey(const Key('journal-editor')), findsNothing);
    expect(find.textContaining('nie jest tekstem UTF-8'), findsOneWidget);
  });
}
