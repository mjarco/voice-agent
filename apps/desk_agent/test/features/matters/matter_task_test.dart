import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/main.dart';

import '../../app/keys.dart';

/// A34 D3: a commitment's page leads to its matter, and the matter opens
/// with that task chosen ("widok zobowiązania ze sprawy powinien
/// przynajmniej do tej sprawy linkować / a może nawet … widokiem sprawy z
/// wybranym zadaniem").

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

Future<ProviderContainer> _app(WidgetTester t) async {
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
    ..detailsById['r2'] = _task('r2', 'Kupić fugę');
  final container = ProviderContainer(
    overrides: [
      mattersRepositoryProvider.overrideWithValue(matters),
      mattersClockProvider.overrideWithValue(() => DateTime(2026, 12, 24)),
      routinesRepositoryProvider.overrideWithValue(routines),
    ],
  );
  addTearDown(container.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const DeskAgentApp(),
    ),
  );
  await t.pumpAndSettle();
  return container;
}

String? _cursor(ProviderContainer c) =>
    activeTabContainer(c).read(shortcutTargetsProvider).list?.cursorId;

void main() {
  testWidgets('a matter opened for one of its tasks has the cursor on it', (
    t,
  ) async {
    final c = await _app(t);
    activeTabContainer(c).read(pageRequestProvider.notifier).state = const MatterPageRequest(
      'm1',
      taskId: 'r2',
    );
    await t.pumpAndSettle();
    expect(find.byType(MatterPage), findsOneWidget);
    expect(_cursor(c), 'task-r2');
    // A real cursor: the arrows go on from it ("Kupić fugę" is listed
    // first, "Zadzwonić do hydraulika" under it).
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(_cursor(c), 'task-r1');
  });

  testWidgets('a double click on a task opens its page; its matter link goes back '
      'to the matter, with the task chosen', (t) async {
    final c = await _app(t);
    activeTabContainer(c).read(pageRequestProvider.notifier).state = const MatterPageRequest('m1');
    await t.pumpAndSettle();
    await t.tap(find.text('Kupić fugę'));
    await t.tap(find.text('Kupić fugę').first);
    await t.pumpAndSettle();
    expect(find.byType(RoutineDetailScreen), findsOneWidget);

    final link = find.byKey(const Key('routine-matter'));
    expect(link, findsOneWidget);
    expect(find.text('Sprawa:'), findsOneWidget);
    await t.tap(link);
    await t.pumpAndSettle();
    expect(find.byType(RoutineDetailScreen), findsNothing);
    expect(
      find.byType(MatterPage),
      findsOneWidget,
      reason: 'back to the same page, not a second one over it',
    );
    expect(_cursor(c), 'task-r2');
  });

  testWidgets('a commitment opened elsewhere opens its matter beside the '
      'rail, with the task chosen', (t) async {
    final c = await _app(t);
    activeTabContainer(c).read(pageRequestProvider.notifier).state = const RoutinePageRequest('r2');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('routine-matter')));
    await t.pumpAndSettle();
    expect(find.byType(MatterPage).hitTestable(), findsOneWidget);
    expect(_cursor(c), 'task-r2');
  });
}
