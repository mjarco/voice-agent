import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/before_quit.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/files/writing_field.dart';
import 'package:desk_agent/features/journal/journal_preview.dart';
import 'package:desk_agent/features/journal/journal_screen.dart';
import 'package:desk_agent/features/journal/journal_side.dart';
import 'package:desk_agent/features/journal/journal_week.dart';

import '../../app/keys.dart';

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
  Completer<void>? holdWrite;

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
    await holdWrite?.future;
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
        child: const MaterialApp(
          home: DeskKeys(child: Scaffold(body: JournalScreen())),
        ),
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
    expect(state(t), 'Zapisze się za chwilę');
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
    expect(find.byKey(const Key('journal-written-1')), findsOneWidget);
    final ahead = find.descendant(
      of: find.byKey(const Key('journal-day-2')),
      matching: find.byType(InkWell),
    );
    expect(t.widget<InkWell>(ahead).onTap, isNull);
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
    expect(repo.textOf(_w53), contains('KONIEC'));
    for (var i = 0; i < 125; i++) {
      await type(t, 'b');
      await t.pump(const Duration(seconds: 1));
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

  // ── The side panel and the writing (Z14) ─────────────────────────────────

  JournalPreviewState preview(WidgetTester t) =>
      t.state(find.byType(JournalPreview, skipOffstage: false));
  double scrolled(WidgetTester t, String key) => t
      .widget<SingleChildScrollView>(find.byKey(Key(key), skipOffstage: false))
      .controller!
      .offset;
  String long(int n) =>
      '$_title\n\n## wtorek, 29 grudnia\n\n'
      '${[for (var i = 0; i < n; i++) 'Akapit $i.'].join('\n\n')}\n';

  testWidgets('saved 7 s after the last key or move of the caret, at once '
      'when the field is left', (t) async {
    final repo = _Files(files: {_w53: file});
    await pump(t, repo);
    await type(t, ' dwa');
    await t.pump(const Duration(seconds: 5));
    field(t).selection = const TextSelection.collapsed(offset: 3);
    await t.pump(const Duration(seconds: 5));
    expect(repo.textOf(_w53), isNot(contains('dwa')));
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(repo.textOf(_w53), contains('raz dwa'));

    field(t).selection = TextSelection.collapsed(
      offset: field(t).text.indexOf('dwa') + 3,
    );
    await type(t, ' trzy');
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pump();
    await t.pump();
    expect(repo.textOf(_w53), contains('dwa trzy'));
    await t.pumpAndSettle();
  });

  testWidgets('three free lines stay under the line being written', (t) async {
    final repo = _Files(files: {_w53: long(80)});
    await pump(t, repo);
    await type(t, '!');
    await t.pumpAndSettle();
    final editable = t.state<EditableTextState>(
      find.descendant(
        of: find.byKey(const Key('journal-editor')),
        matching: find.byType(EditableText),
      ),
    );
    final render = editable.renderEditable;
    final caret = render.localToGlobal(
      render.getLocalRectForCaret(field(t).selection.extent).bottomLeft,
    );
    final room = t.getRect(find.byType(WritingField));
    expect(room.bottom - caret.dy, greaterThanOrEqualTo(3 * 18.2 - 1));
    expect(room.bottom - caret.dy, lessThan(120));
    expect(caret.dy, greaterThan(room.top));
  });

  testWidgets('the preview goes along with the writing, not once scrolled '
      'away, and again when scrolled back or asked', (t) async {
    final repo = _Files(files: {_w53: long(80)});
    await pump(t, repo);
    final end = scrolled(t, 'journal-preview');
    expect(end, greaterThan(500), reason: 'it opens where the caret is');

    final at = t.getCenter(find.byKey(const Key('journal-preview')));
    Future<void> wheel(double dy) async {
      await t.sendEventToBinding(
        PointerScrollEvent(position: at, scrollDelta: Offset(0, dy)),
      );
      await t.pumpAndSettle();
    }

    await wheel(-600);
    expect(preview(t).follows, isFalse);
    final held = scrolled(t, 'journal-preview');
    await type(t, '\n\nNowy akapit.');
    await t.pumpAndSettle();
    expect(scrolled(t, 'journal-preview'), held);

    await wheel(5000);
    expect(preview(t).follows, isTrue);
    expect(find.byKey(const Key('journal-follow')), findsNothing);

    await wheel(-600);
    await t.tap(find.byKey(const Key('journal-follow')));
    await t.pumpAndSettle();
    expect(preview(t).follows, isTrue);
    expect(scrolled(t, 'journal-preview'), greaterThan(held));

    await wheel(-600);
    await t.tap(find.byKey(const Key('journal-day-0')));
    await t.pumpAndSettle();
    expect(preview(t).follows, isTrue);
    expect(scrolled(t, 'journal-preview'), lessThan(100));
    await saved(t);
  });

  testWidgets('another file beside: chosen, kept, still while writing; the '
      'panel closed and opened by its key', (t) async {
    const note = 'matters/remont/pomiary.md';
    final repo = _Files(
      files: {
        _w53: file,
        note: [for (var i = 0; i < 80; i++) 'Pomiar $i.'].join('\n\n'),
        'matters/remont/plan.pdf': 'x',
      },
    );
    final c = await pump(t, repo);
    await t.tap(find.text('Materiał'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('material-matters')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('material-matters/remont')));
    await t.pumpAndSettle();
    expect(
      t
          .widget<ListTile>(
            find.byKey(const Key('material-matters/remont/plan.pdf')),
          )
          .enabled,
      isFalse,
    );
    await t.tap(find.byKey(const Key('material-$note')));
    await t.pumpAndSettle();
    expect(find.text('Pomiar 0.'), findsOneWidget);
    expect(find.text('Pomiar 79.', skipOffstage: false), findsOneWidget);

    double place() =>
        t.getTopLeft(find.text('Pomiar 0.', skipOffstage: false)).dy;
    await t.drag(
      find.byKey(const Key('journal-material')),
      const Offset(0, -200),
      kind: PointerDeviceKind.trackpad,
    );
    await t.pumpAndSettle();
    final held = place();
    await t.tap(find.byKey(const Key('journal-editor')));
    await type(t, 'pisz');
    await t.pumpAndSettle();
    expect(place(), held);

    void side() =>
        c.read(shortcutTargetsProvider).resolve((s) => s.scope.onSide)!();
    final narrow = t.getSize(find.byType(WritingField)).width;
    side();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('journal-side')), findsNothing);
    expect(
      t.getSize(find.byType(WritingField)).width,
      greaterThan(narrow * 1.9),
    );
    side();
    await t.pumpAndSettle();
    expect(place(), held);
    await saved(t);

    final kept = (await SharedPreferences.getInstance()).getString(
      JournalSideController.prefsKey,
    )!;
    await t.pumpWidget(const SizedBox());
    await pump(t, repo, prefs: {JournalSideController.prefsKey: kept});
    expect(find.byKey(const Key('journal-material-name')), findsOneWidget);
    expect(find.text('Pomiar 0.'), findsOneWidget);
  });

  testWidgets('a narrow window: the panel in the place of the text, and back', (
    t,
  ) async {
    final repo = _Files(files: {_w53: file});
    final c = await pump(t, repo);
    await type(t, ' dwa');
    t.view.physicalSize = const Size(760, 900);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('journal-side')), findsNothing);
    expect(field(t).text, contains('raz dwa'));
    c.read(shortcutTargetsProvider).resolve((s) => s.scope.onSide)!();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('journal-side')), findsOneWidget);
    expect(find.byKey(const Key('journal-editor')), findsNothing);
    await t.tap(find.byKey(const Key('journal-day-1')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('journal-editor')), findsOneWidget);
    await type(t, ' trzy');
    expect(field(t).text, contains('raz dwa trzy'));
    await saved(t);
  });

  testWidgets('left during a save, the later words go out at once after it; '
      'the file opens then', (t) async {
    final repo = _Files(files: {_w53: file});
    await pump(t, repo);
    await type(t, ' dwa');
    final hold = repo.holdWrite = Completer();
    await t.tap(find.byKey(const Key('journal-side-open')));
    await t.pump();
    await type(t, ' trzy');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(find.byType(FilePage), findsNothing);
    repo.holdWrite = null;
    hold.complete();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(repo.textOf(_w53), contains('raz dwa trzy'));
    await t.pumpAndSettle();
    expect(find.byType(FilePage), findsOneWidget);
  });

  testWidgets('"Wróć do pisania" gives the keyboard back; a click on the '
      "scrollbar's track counts as a hand; another week is followed afresh; "
      'a lower window keeps the caret in sight', (t) async {
    final repo = _Files(
      files: {
        _w53: long(80),
        _w52:
            '# Dziennik, tydzień 52 (21–27 grudnia)\n\n## wtorek, 22 grudnia'
            '\n\n${[for (var i = 0; i < 80; i++) 'Dawny $i.'].join('\n\n')}\n',
      },
    );
    await pump(t, repo);
    final end = scrolled(t, 'journal-preview');
    // What a click on the track and the keys call.
    unawaited(
      t
          .widget<SingleChildScrollView>(
            find.byKey(const Key('journal-preview')),
          )
          .controller!
          .position
          .moveTo(end - 500, duration: const Duration(milliseconds: 100)),
    );
    await t.pumpAndSettle();
    expect(scrolled(t, 'journal-preview'), lessThan(end));
    expect(preview(t).follows, isFalse);

    await t.tap(find.byKey(const Key('journal-follow')));
    await t.pumpAndSettle();
    expect(
      t
          .widget<TextField>(find.byKey(const Key('journal-editor')))
          .focusNode!
          .hasFocus,
      isTrue,
    );
    expect(scrolled(t, 'journal-preview'), closeTo(end, 2));

    t.view.physicalSize = const Size(1300, 600);
    await t.pumpAndSettle();
    expect(scrolled(t, 'journal-preview'), greaterThan(end + 200));

    await t.sendEventToBinding(
      PointerScrollEvent(
        position: t.getCenter(find.byKey(const Key('journal-preview'))),
        scrollDelta: const Offset(0, -700),
      ),
    );
    await t.pumpAndSettle();
    expect(preview(t).follows, isFalse);
    await t.tap(find.byKey(const Key('journal-earlier')));
    await t.pumpAndSettle();
    expect(preview(t).follows, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('words after a name in brackets are no link definition', (
    t,
  ) async {
    final repo = _Files(
      files: {
        _w53:
            '$_title\n\n## wtorek, 29 grudnia\n\n'
            '[Osoba]: powiedziała, że przyjdzie\n\n[inny] akapit\n',
      },
    );
    await pump(t, repo);
    expect(
      find.descendant(
        of: find.byType(JournalPreview),
        matching: find.textContaining('że przyjdzie'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('⇧⌘K puts a link in; in the preview it opens in the panel; the '
      'name of the file lists the recent ones', (t) async {
    const plan = 'matters/remont/plan łazienki.md';
    const other = 'matters/remont/inne.md';
    final repo = _Files(
      files: {_w53: file, plan: '# Plan\n\n[inne](inne.md)', other: '# Inne'},
    );
    await pump(t, repo);
    final text = field(t);
    text.selection = TextSelection.collapsed(offset: text.text.length);
    final before = text.text;
    await press(t, LogicalKeyboardKey.keyK, meta: true, shift: true);
    await t.enterText(find.byKey(const Key('link-search')), 'pln laz');
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.enter);
    expect(find.byKey(const Key('link-picker')), findsNothing);
    expect(
      field(t).text,
      '$before[plan łazienki](../../remont/plan%20%C5%82azienki.md)',
    );
    await saved(t);

    final link = find.textContaining('plan łazienki', findRichText: true);
    await t.tapOnText(find.textRange.ofSubstring('plan łazienki'));
    await t.pumpAndSettle();
    expect(link, findsWidgets);
    expect(find.text('Plan'), findsOneWidget);
    expect(find.byType(JournalScreen), findsOneWidget);
    await t.tapOnText(find.textRange.ofSubstring('inne'));
    await t.pumpAndSettle();
    expect(find.text('Inne'), findsOneWidget);

    await t.tap(find.byKey(const Key('journal-material-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('journal-recent-$plan')));
    await t.pumpAndSettle();
    expect(find.text('Plan'), findsOneWidget);
  });

  testWidgets('a link over a whole line leaves the line\'s end', (t) async {
    const note = 'matters/remont/plan.md';
    await pump(t, _Files(files: {_w53: file, note: '# Plan'}));
    final text = field(t);
    text.text = 'raz dwa\n## środa\n';
    text.selection = const TextSelection(baseOffset: 0, extentOffset: 8);
    await press(t, LogicalKeyboardKey.keyK, meta: true, shift: true);
    await t.tap(find.byKey(const Key('link-$note')));
    await t.pumpAndSettle();
    expect(field(t).text, '[raz dwa](../../remont/plan.md)\n## środa\n');
    await saved(t);
  });
}
