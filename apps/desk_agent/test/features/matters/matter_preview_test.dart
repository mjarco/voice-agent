import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/testing/fake_files_repository.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/progress.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/common/files/preview_card.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import '../../app/keys.dart';

final _today = DateTime(2026, 12, 22, 10);

Routine _task(String id, String name, {String? description}) => Routine(
  id: id,
  name: name,
  kind: RoutineKind.oneOff,
  dueOn: '2026-12-23',
  nextDue: '2026-12-23',
  startTime: '10:00',
  description: description,
  steps: description == null
      ? const []
      : const [
          RoutineStep(id: 's1', text: 'zadzwonić', sortOrder: 0, done: true),
          RoutineStep(id: 's2', text: 'zapłacić', sortOrder: 1),
        ],
  status: RoutineStatus.active,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  late FakeMattersRepository repo;
  late FakeFilesRepository files;
  late FakeRoutinesRepository routines;
  late ProviderContainer container;

  Finder key(String k) => find.byKey(Key(k));
  Finder shown(Finder f) =>
      find.descendant(of: key('matter-preview'), matching: f);
  String title(WidgetTester t) {
    final name = shown(key('routine-name'));
    final read = shown(key('routine-name-text'));
    return name.evaluate().isNotEmpty
        ? t.widget<TextField>(name).controller!.text
        : read.evaluate().isNotEmpty
        ? t.widget<Text>(read).data!
        : t.widget<Text>(key('matter-preview-title')).data!;
  }

  Future<void> open(
    WidgetTester t, {
    double width = 1400,
    String? taskId,
    Map<String, dynamic> more = const {'children': <String>[]},
  }) async {
    t.view.physicalSize = Size(width, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final m = MatterSummary.fromMap({
      'id': 'm1',
      'title': 'Remont',
      'status': 'active',
      ...more,
    });
    repo = FakeMattersRepository(
      matters: [m],
      details: {
        'm1': MatterDetail(
          matter: m,
          links: [
            MatterLink(
              id: 'l1',
              kind: MatterLinkKind.conversation,
              targetId: 'c1',
              label: 'O płytkach',
              createdAt: DateTime(2026, 12, 20),
            ),
          ],
        ),
      },
    );
    repo.tasks['m1'] = [
      _task('r1', 'Hydraulik', description: 'ul. Długa 5'),
      _task('r2', 'Malarz'),
    ];
    routines = FakeRoutinesRepository();
    for (final r in repo.tasks['m1']!) {
      routines.detailsById[r.id] = r;
    }
    files = FakeFilesRepository(
      files: {
        'matters/m1/notatka.md': '# Wymiary\n\n120 na 80',
        'matters/m1/plan.pdf': 'x',
      },
    );
    files.ownerFolders[MatterFilesOwner('m1')] = 'matters/m1';
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          mattersRepositoryProvider.overrideWithValue(repo),
          filesRepositoryProvider.overrideWithValue(files),
          routinesRepositoryProvider.overrideWithValue(routines),
          routinesClockProvider.overrideWithValue(() => _today),
          mattersClockProvider.overrideWithValue(() => _today),
        ],
        child: MaterialApp(
          home: DeskKeys(
            child: MatterPage(matterId: 'm1', taskId: taskId),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    container = ProviderScope.containerOf(t.element(find.byType(MatterPage)));
  }

  testWidgets('↓ walks the tasks, then the files, and each is previewed; '
      'Historia keeps the last one', (t) async {
    await open(t);
    expect(key('matter-preview'), findsNothing);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'Hydraulik');
    expect(shown(find.textContaining('2026-12-23')), findsWidgets);
    expect(shown(find.text('ul. Długa 5')), findsOneWidget);
    expect(shown(find.text('zapłacić')), findsOneWidget);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'Malarz');
    expect(shown(find.text('zapłacić')), findsNothing);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'notatka.md');
    expect(shown(find.text('Wymiary')), findsOneWidget);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'plan.pdf');
    expect(shown(key('preview-system')), findsOneWidget);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'plan.pdf');
    // A preview is no opening of the file: only the note was read.
    expect(files.calls.where((c) => c.startsWith('read')), [
      'read matters/m1/notatka.md',
    ]);
  });

  testWidgets('a click previews, a second one or Enter opens', (t) async {
    await open(t);
    await t.tap(key('matter-task-r2'));
    await t.pumpAndSettle();
    expect(title(t), 'Malarz');
    expect(container.read(pageRequestProvider), isNull);
    await press(t, LogicalKeyboardKey.enter);
    expect(
      container.read(pageRequestProvider),
      isA<RoutinePageRequest>().having((r) => r.routineId, 'id', 'r2'),
    );
    container.read(pageRequestProvider.notifier).state = null;
    await t.tap(key('matter-task-r1'));
    await t.pump();
    expect(title(t), 'Hydraulik');
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    expect(container.read(pageRequestProvider), isA<RoutinePageRequest>());
    await t.tap(key('files-row-notatka.md'));
    await t.pumpAndSettle();
    expect(find.byType(FilePage), findsNothing);
    await t.tap(key('matter-preview-open'));
    await t.pumpAndSettle();
    expect(find.byType(FilePage), findsOneWidget);
  });

  testWidgets('✕ closes it, and a click on the same row brings it back; a '
      'task gone from the agenda takes its preview along', (t) async {
    await open(t, taskId: 'r1');
    expect(title(t), 'Hydraulik');
    await t.tap(key('matter-preview-close'));
    await t.pumpAndSettle();
    expect(key('matter-preview'), findsNothing);
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    expect(title(t), 'Hydraulik');
    repo.tasks['m1'] = [_task('r2', 'Malarz')];
    container.invalidate(matterRoutinesProvider('m1'));
    await t.pumpAndSettle();
    expect(key('matter-preview'), findsNothing);
  });

  testWidgets('what is typed in Historia stays as the preview comes and goes', (
    t,
  ) async {
    await open(t);
    final field = find.descendant(
      of: find.byType(ProgressField),
      matching: find.byType(TextField),
    );
    await t.enterText(field, 'zadzwoniłem');
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    expect(find.text('zadzwoniłem'), findsOneWidget);
    await t.tap(key('matter-preview-close'));
    await t.pumpAndSettle();
    expect(find.text('zadzwoniłem'), findsOneWidget);
  });

  testWidgets('a note changed elsewhere is read again', (t) async {
    await open(t);
    await t.tap(key('files-row-notatka.md'));
    await t.pumpAndSettle();
    files.put('matters/m1/notatka.md', '# Nowe'.codeUnits);
    await press(t, LogicalKeyboardKey.keyR, meta: true);
    expect(shown(find.text('Nowe')), findsOneWidget);
  });

  testWidgets('scrolled down in Historia, the preview comes into sight', (
    t,
  ) async {
    await open(t);
    repo.details['m1'] = MatterDetail(
      matter: repo.details['m1']!.matter,
      timeline: [
        for (var i = 0; i < 60; i++)
          MatterEntry(
            id: 'e$i',
            kind: MatterEntryKind.note,
            text: 'wpis $i',
            createdAt: DateTime(2026, 12, 1).add(Duration(hours: i)),
          ),
      ],
    );
    container.invalidate(matterDetailProvider('m1'));
    await t.pumpAndSettle();
    await t.drag(find.text('Historia'), const Offset(0, -1500));
    await t.pumpAndSettle();
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    final box = t.getRect(key('matter-preview'));
    expect(box.top, greaterThanOrEqualTo(0));
    expect(box.height, greaterThanOrEqualTo(PreviewCard.height));
    expect(box.bottom, lessThanOrEqualTo(1000));
  });

  testWidgets('a click takes the keys from a focused button, and ↓ goes on '
      'from the place of a clicked row that has gone', (t) async {
    await open(t);
    Focus.of(t.element(find.text('Dodaj zadanie'))).requestFocus();
    await t.pump();
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.enter);
    expect(container.read(pageRequestProvider), isA<RoutinePageRequest>());
    repo.tasks['m1'] = [_task('r2', 'Malarz')];
    container.invalidate(matterRoutinesProvider('m1'));
    await t.pumpAndSettle();
    await t.tap(key('files-row-notatka.md'));
    await t.pumpAndSettle();
    await files.delete(
      'matters/m1/notatka.md',
      etag: files.etagOf('matters/m1/notatka.md')!,
    );
    await press(t, LogicalKeyboardKey.keyR, meta: true);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'plan.pdf');
  });

  testWidgets('a click into the preview leaves the arrows to the list; a long '
      'note shows its start', (t) async {
    await open(t);
    files.put('matters/m1/notatka.md', ('wiersz\n\n' * 3000).codeUnits);
    await t.tap(key('files-row-notatka.md'));
    await t.pumpAndSettle();
    expect(key('preview-cut'), findsOneWidget);
    await t.tap(shown(find.text('wiersz')).first);
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'plan.pdf');
  });

  testWidgets('a low window: ↓ still reaches the files, and Historia keeps '
      'its text out of sight', (t) async {
    await open(t);
    t.view.physicalSize = const Size(1400, 420);
    await t.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(ProgressField),
      matching: find.byType(TextField),
    );
    await t.enterText(field, 'zadzwoniłem');
    await t.pump();
    await t.tapAt(const Offset(300, 200));
    WindowKeys.take(t.element(find.byType(MatterPage)));
    await t.pump();
    for (var i = 0; i < 3; i++) {
      await press(t, LogicalKeyboardKey.arrowDown);
    }
    expect(title(t), 'notatka.md');
    await t.tap(key('matter-preview-close'));
    await t.pumpAndSettle();
    expect(find.text('zadzwoniłem', skipOffstage: false), findsOneWidget);
  });

  testWidgets('E writes the name in the preview, ⌘S saves it; the order is '
      'the owner\'s, and its steps are no rows of the page', (t) async {
    await open(t);
    await press(t, LogicalKeyboardKey.arrowDown);
    double top(String k) => t.getTopLeft(shown(key(k))).dy;
    expect(top('routine-name'), lessThan(top('routine-done')));
    expect(top('routine-done'), lessThan(top('routine-term')));
    expect(top('routine-term'), lessThan(top('routine-description')));
    expect(top('routine-description'), lessThan(top('routine-step-0')));
    await press(t, LogicalKeyboardKey.keyE);
    expect(container.read(pageRequestProvider), isNull);
    t.testTextInput.enterText('Hydraulik Nowak');
    await t.pump();
    expect(shown(key('routine-save')), findsOneWidget);
    routines.saveAnswers.add(_task('r1', 'Hydraulik Nowak'));
    routines.detailsById['r1'] = _task('r1', 'Hydraulik Nowak');
    await press(t, LogicalKeyboardKey.keyS, meta: true);
    expect(routines.calls, contains('edit r1'));
    expect(shown(key('routine-save')), findsNothing);
    // From a row not previewed yet, too.
    await press(t, LogicalKeyboardKey.escape);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(title(t), 'Malarz');
  });

  testWidgets('another row asks about unsaved text: back to it, or dropped', (
    t,
  ) async {
    await open(t);
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    await t.enterText(shown(key('routine-description')), 'inny adres');
    await t.tap(key('matter-task-r2'));
    await t.pumpAndSettle();
    expect(key('routine-unsaved'), findsOneWidget);
    await t.tap(find.text('Wróć'));
    await t.pumpAndSettle();
    expect(title(t), 'Hydraulik');
    expect(shown(find.text('inny adres')), findsOneWidget);
    // Neither a narrow window nor the task's leaving takes the text.
    t.view.physicalSize = const Size(800, 1000);
    await t.pumpAndSettle();
    expect(shown(find.text('inny adres')), findsOneWidget);
    t.view.physicalSize = const Size(1400, 1000);
    repo.tasks['m1'] = [_task('r2', 'Malarz')];
    container.invalidate(matterRoutinesProvider('m1'));
    await t.pumpAndSettle();
    expect(shown(find.text('inny adres')), findsOneWidget);
    await t.tap(key('matter-task-r2'));
    await t.pumpAndSettle();
    await t.tap(key('routine-unsaved-discard'));
    await t.pumpAndSettle();
    expect(title(t), 'Malarz');
    expect(routines.calls.where((c) => c.startsWith('edit')), isEmpty);
  });

  testWidgets('unsaved text outlives a failed read and a scroll in a narrow '
      'window; the row\'s ✓ asks about it', (t) async {
    await open(t);
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    await t.enterText(shown(key('routine-description')), 'inny adres');
    final detail = repo.details.remove('m1')!;
    container.invalidate(matterDetailProvider('m1'));
    await t.pumpAndSettle();
    expect(shown(find.text('inny adres')), findsOneWidget);
    repo.details['m1'] = detail;
    t.view.physicalSize = const Size(800, 500);
    await t.pumpAndSettle();
    final list = find.byKey(const Key('matter-page-list'));
    await t.drag(list, const Offset(0, -2000));
    await t.pumpAndSettle();
    await t.drag(list, const Offset(0, 4000));
    await t.pumpAndSettle();
    expect(shown(find.text('inny adres')), findsOneWidget);
    t.view.physicalSize = const Size(1400, 1000);
    await t.pumpAndSettle();
    await t.tap(key('matter-task-done-r1'));
    await t.pumpAndSettle();
    expect(key('routine-unsaved'), findsOneWidget);
    // Nothing but an answer closes it: a double click's second click.
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(key('routine-unsaved'), findsOneWidget);
    await t.tap(find.text('Wróć'));
    await t.pumpAndSettle();
    expect(repo.calls.where((c) => c.contains('resolve')), isEmpty);
    // Dropped where it no longer has a reason to be: gone at once.
    t.view.physicalSize = const Size(800, 1000);
    await t.pumpAndSettle();
    await t.ensureVisible(shown(key('routine-discard')));
    await t.pumpAndSettle();
    await t.tap(shown(key('routine-discard')));
    await t.pumpAndSettle();
    expect(key('matter-preview'), findsNothing);
  });

  testWidgets('Tab goes on through the preview, its steps too', (t) async {
    await open(t);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.keyE);
    final preview = t.element(key('matter-preview'));
    var steps = false;
    for (var i = 0; i < 9; i++) {
      await press(t, LogicalKeyboardKey.tab);
      final at = FocusManager.instance.primaryFocus!.context!;
      var inside = false;
      at.visitAncestorElements((e) {
        inside = inside || identical(e, preview);
        steps = steps || e.widget.key == const Key('step-tick-0');
        return !inside;
      });
      expect(inside, isTrue, reason: 'Tab ${i + 1}');
    }
    for (var i = 0; i < 6 && !steps; i++) {
      await press(t, LogicalKeyboardKey.tab);
      FocusManager.instance.primaryFocus!.context!.visitAncestorElements((e) {
        steps = steps || e.widget.key == const Key('step-tick-0');
        return !steps;
      });
    }
    expect(steps, isTrue);
  });

  testWidgets('E on another row, saved first: the cursor is in its name', (
    t,
  ) async {
    await open(t);
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.keyE);
    t.testTextInput.enterText('Hydraulik Nowak');
    await t.pump();
    routines.saveAnswers.add(_task('r1', 'Hydraulik Nowak'));
    routines.detailsById['r1'] = _task('r1', 'Hydraulik Nowak');
    await press(t, LogicalKeyboardKey.escape);
    await press(t, LogicalKeyboardKey.arrowDown);
    await t.tap(key('routine-unsaved-save'));
    await t.pumpAndSettle();
    expect(title(t), 'Malarz');
    await press(t, LogicalKeyboardKey.keyE);
    expect(
      t.widget<TextField>(shown(key('routine-name'))).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('Zrobione in the preview, taken back with Cofnij', (t) async {
    await open(t);
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    repo.tasks['m1'] = [_task('r2', 'Malarz')];
    await t.tap(shown(key('routine-done')));
    await t.pumpAndSettle();
    expect(routines.calls, contains('resolve r1 null done'));
    expect(key('matter-preview'), findsNothing);
    await t.tap(find.text('Cofnij'));
    await t.pumpAndSettle();
    expect(routines.calls, contains('unresolve r1 null'));
  });

  testWidgets('one column: no preview, a click opens', (t) async {
    await open(t, width: 800);
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    expect(key('matter-preview'), findsNothing);
    expect(container.read(pageRequestProvider), isA<RoutinePageRequest>());
  });

  testWidgets('no mini matters: no block, the progress in the state card, '
      '⌘⇧N makes the first one', (t) async {
    await open(
      t,
      more: {
        'children': <String>[],
        'progress': {'done': 1, 'open': 2, 'overdue': 0, 'held': 0},
      },
    );
    expect(key('matter-mini-block'), findsNothing);
    expect(find.text('1 z 3 zrobione'), findsOneWidget);
    await press(t, LogicalKeyboardKey.keyN, meta: true, shift: true);
    expect(find.text('Nowa mini sprawa w: Remont'), findsOneWidget);
  });

  testWidgets('a task not done today goes to another day from its row and '
      'has the button in the preview', (t) async {
    await open(t);
    await t.tap(key('matter-task-skip-r1'));
    await t.pumpAndSettle();
    await t.ensureVisible(key('not-done-in-7'));
    await t.tap(key('not-done-in-7'));
    await t.pumpAndSettle();
    expect(routines.calls.where((c) => c.startsWith('postpone')), hasLength(1));

    await press(t, LogicalKeyboardKey.arrowDown);
    expect(shown(key('routine-skip')), findsOneWidget);
  });

  testWidgets('folders of the files open in place, and what is in them is '
      'previewed', (t) async {
    await open(t);
    files.put('matters/m1/hydraulik/oferta.md', '# Oferta'.codeUnits);
    container.invalidate(ownerFolderProvider(const MatterFilesOwner('m1')));
    await t.pumpAndSettle();
    expect(key('files-row-oferta.md'), findsNothing);
    await t.ensureVisible(key('files-row-plan.pdf'));
    await t.pumpAndSettle();
    await t.tap(key('files-row-hydraulik'));
    await t.pumpAndSettle();
    await t.ensureVisible(key('files-row-oferta.md'));
    await t.pumpAndSettle();
    await t.tap(key('files-row-oferta.md'));
    await t.pumpAndSettle();
    expect(title(t), 'oferta.md');
    expect(shown(find.text('Oferta')), findsOneWidget);
    await t.tap(key('files-row-hydraulik'));
    await t.pumpAndSettle();
    expect(key('files-row-oferta.md'), findsNothing);
    expect(find.byType(FilePage), findsNothing);
  });

  testWidgets('the columns and the preview go with the edge dragged', (
    t,
  ) async {
    await open(t);
    await t.tap(key('matter-task-r1'));
    await t.pumpAndSettle();
    Future<void> drag(String name, Offset by) async {
      await t.timedDrag(key(name), by, const Duration(milliseconds: 300));
      await t.pumpAndSettle();
    }

    final left = t.getSize(key('matter-page-list')).width;
    await drag('resize-columns.matter', const Offset(-120, 0));
    expect(t.getSize(key('matter-page-list')).width, closeTo(left - 120, 25));
    final edge = t.getCenter(key('resize-matter.preview')).dy;
    await drag('resize-matter.preview', const Offset(0, -100));
    expect(
      t.getCenter(key('resize-matter.preview')).dy,
      closeTo(edge - 100, 25),
    );
    // Two fingers over an edge scroll; they do not resize.
    final width = t.getSize(key('matter-page-list')).width;
    await t.drag(
      key('resize-columns.matter'),
      const Offset(150, 0),
      kind: PointerDeviceKind.trackpad,
    );
    await t.pumpAndSettle();
    expect(t.getSize(key('matter-page-list')).width, width);
  });
}
