import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:pa_core/features/routines/data/routines_commitment_port.dart';
import 'package:pa_core/features/routines/domain/routines_repository.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';
import 'package:voice_agent/core/widgets/step_ticks.dart';

const _steps = [
  RoutineStep(
    text: 'Zupa',
    sortOrder: 0,
    id: 's1',
    recipe: (id: 'm1', name: 'Rosół'),
  ),
  RoutineStep(text: 'Chleb', sortOrder: 1, id: 's2', done: true),
];

Widget _app(
  FakeRoutinesRepository repo, {
  List<RoutineStep> steps = _steps,
  bool canTick = true,
  String? day,
}) => ProviderScope(
  overrides: [
    commitmentPortProvider.overrideWithValue(RoutinesCommitmentPort(repo)),
  ],
  child: MaterialApp.router(
    routerConfig: GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: StepTicks(
              commitmentId: 'r1',
              steps: steps,
              canTick: canTick,
              day: day,
            ),
          ),
        ),
        GoRoute(
          path: '/diet/own-meals/:id',
          builder: (_, s) => Text('recipe ${s.pathParameters['id']}'),
        ),
      ],
    ),
  ),
);

bool? _box(WidgetTester tester, int i) =>
    tester.widget<Checkbox>(find.byKey(Key('step-tick-$i'))).value;

void main() {
  late FakeRoutinesRepository repo;
  setUp(() => repo = FakeRoutinesRepository());

  testWidgets('ticks a step of its day and takes a tick back', (tester) async {
    await tester.pumpWidget(_app(repo, day: '2027-01-01'));
    await tester.tap(find.byKey(const Key('step-tick-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chleb'));
    await tester.pumpAndSettle();
    expect(repo.calls, ['tick s1 2027-01-01', 'untick s2 2027-01-01']);
    // Shown before the page reads it again.
    expect(_box(tester, 0), isTrue);
    expect(_box(tester, 1), isFalse);
  });

  testWidgets('a refused tick goes back', (tester) async {
    repo.actionError = RoutinesGeneralException('offline');
    await tester.pumpWidget(_app(repo));
    await tester.tap(find.byKey(const Key('step-tick-0')));
    await tester.pumpAndSettle();
    expect(_box(tester, 0), isFalse);
    expect(find.text('Nie zapisano: offline'), findsOneWidget);
  });

  testWidgets('one over, or from an older server, is only shown', (
    tester,
  ) async {
    await tester.pumpWidget(_app(repo, canTick: false));
    await tester.tap(find.byKey(const Key('step-tick-0')));
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);

    await tester.pumpWidget(
      _app(repo, steps: const [RoutineStep(text: 'Stary', sortOrder: 0)]),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a step opens its recipe', (tester) async {
    await tester.pumpWidget(_app(repo));
    await tester.tap(find.byKey(const Key('step-recipe-0')));
    await tester.pumpAndSettle();
    expect(find.text('recipe m1'), findsOneWidget);
  });
}
