import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/main.dart';

import 'keys.dart';

Routine _task(String id, String name) => Routine(
  id: id,
  name: name,
  kind: RoutineKind.someday,
  status: RoutineStatus.active,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  matterId: 'm1',
  matterTitle: 'Remont łazienki',
);

/// The window on a matter with two tasks, its page open.
Future<ProviderContainer> _onMatter(WidgetTester t, {String? taskId}) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final remont = MatterSummary.fromMap({
    'id': 'm1',
    'title': 'Remont łazienki',
    'status': 'active',
  });
  final matters = FakeMattersRepository(
    matters: [remont],
    details: {'m1': MatterDetail(matter: remont)},
  );
  matters.tasks['m1'] = [
    _task('r1', 'Zadzwonić do hydraulika'),
    _task('r2', 'Kupić fugę'),
  ];
  final routines = FakeRoutinesRepository()
    ..detailsById['r1'] = _task('r1', 'Zadzwonić do hydraulika')
    ..detailsById['r2'] = _task('r2', 'Kupić fugę');
  final c = ProviderContainer(
    overrides: [
      mattersRepositoryProvider.overrideWithValue(matters),
      mattersClockProvider.overrideWithValue(() => DateTime(2026, 12, 24)),
      routinesRepositoryProvider.overrideWithValue(routines),
    ],
  );
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(container: c, child: const DeskAgentApp()),
  );
  await t.pumpAndSettle();
  activeTabContainer(c).read(pageRequestProvider.notifier).state =
      MatterPageRequest('m1', taskId: taskId);
  await t.pumpAndSettle();
  expect(find.byType(MatterPage), findsOneWidget);
  return c;
}

/// ⌘-click and ⌘↩ open a row's view in a new tab (Z2 D10).
void main() {
  testWidgets('a click with ⌘ held opens the row in a new tab behind; a '
      'plain double click after it opens in place', (t) async {
    final c = await _onMatter(t);
    final tabs = c.read(deskTabsProvider);
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.tap(find.text('Kupić fugę'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pumpAndSettle();

    expect(tabs.tabs, hasLength(2));
    expect(tabs.activeIndex, 0);
    // The shown tab stays on the matter.
    expect(find.byType(MatterPage), findsOneWidget);
    expect(find.byType(RoutineDetailScreen), findsNothing);
    // The new one: the matter, and the task over it, so Back leads back.
    final added = tabs.tabs[1];
    expect(added.pages, [isA<MatterPageRequest>(), isA<RoutinePageRequest>()]);
    expect((added.pages.last as RoutinePageRequest).routineId, 'r2');

    tabs.activate(1);
    await t.pumpAndSettle();
    expect(find.byType(RoutineDetailScreen), findsOneWidget);
    await press(t, LogicalKeyboardKey.bracketLeft, meta: true);
    expect(find.byType(MatterPage), findsOneWidget);

    tabs.activate(0);
    await t.pumpAndSettle();
    await t.tap(find.text('Zadzwonić do hydraulika'));
    await t.tap(find.text('Zadzwonić do hydraulika'));
    await t.pumpAndSettle();
    expect(tabs.tabs, hasLength(2));
    expect(find.byType(RoutineDetailScreen), findsOneWidget);
  });

  testWidgets('⌘↩ on the row under the cursor opens it in a new tab; ↩ in '
      'place', (t) async {
    final c = await _onMatter(t, taskId: 'r2');
    final tabs = c.read(deskTabsProvider);
    await press(t, LogicalKeyboardKey.enter, meta: true);
    expect(tabs.tabs, hasLength(2));
    expect(tabs.activeIndex, 0);
    expect((tabs.tabs[1].pages.last as RoutinePageRequest).routineId, 'r2');
    expect(find.byType(RoutineDetailScreen), findsNothing);

    await press(t, LogicalKeyboardKey.enter);
    expect(tabs.tabs, hasLength(2));
    expect(find.byType(RoutineDetailScreen), findsOneWidget);
  });

  test('a page that acts on opening is never sent to a new tab', () {
    final arm = NewTabArm();
    final opened = <PageRequest>[];
    arm.opener = opened.add;
    arm.arm();
    expect(
      arm.divert(const MatterPageRequest('m1', startTalk: 'Hej')),
      isFalse,
    );
    expect(arm.armed, isFalse);
    arm.arm();
    expect(arm.divert(const FilePageRequest('a.md', edit: true)), isFalse);
    arm.arm();
    expect(arm.divert(const MatterPageRequest('m1')), isTrue);
    expect(opened.single, isA<MatterPageRequest>());
    expect(arm.divert(const MatterPageRequest('m2')), isFalse);
  });
}
