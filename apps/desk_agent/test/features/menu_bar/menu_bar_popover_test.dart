import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';

import 'package:desk_agent/features/menu_bar/menu_bar_popover.dart';
import 'package:desk_agent/features/today/today_providers.dart';

class FakeTodayRepository implements TodayRepository {
  FakeTodayRepository(this.view);
  final TodayView view;
  @override
  Future<TodayView> fetchToday() async => view;
  @override
  Future<void> run(TodayAction action) async {}
}

TodayView _view({required bool orange}) => TodayView.fromMap({
      'day': '2026-12-22',
      'agenda': {'items': [], 'line': ''},
      'matters': {'items': []},
      'shopping': {'to_buy': 0, 'line': ''},
      'food': {'line': ''},
      if (orange)
        'attention': {
          'level': 'orange',
          'reasons': ['task_overdue'],
          'line': '2 zadania po terminie.',
        },
    });

Future<void> _pump(WidgetTester tester, {required bool orange}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        todayRepositoryProvider
            .overrideWithValue(FakeTodayRepository(_view(orange: orange))),
      ],
      child: const MaterialApp(home: MenuBarPopover()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the orange attention line and a quick field', (tester) async {
    await _pump(tester, orange: true);

    expect(find.text('2 zadania po terminie.'), findsOneWidget);
    expect(find.text('Napisz do agenta…'), findsOneWidget);
    expect(find.text('Zapytaj o cokolwiek.'), findsOneWidget);
  });

  testWidgets('a quiet day reads as calm', (tester) async {
    await _pump(tester, orange: false);
    expect(find.text('Dzień jest spokojny.'), findsOneWidget);
  });

  testWidgets('the mic button is a disabled placeholder (A5)', (tester) async {
    await _pump(tester, orange: false);
    final mic = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.mic_none_outlined),
        matching: find.byType(IconButton),
      ),
    );
    expect(mic.onPressed, isNull);
  });

  testWidgets('what comes next and the small signs fit the window, also with '
      'large text', (tester) async {
    tester.view.physicalSize = const Size(380, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final scale in [1.0, 1.6]) {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(scale),
          overrides: [
            todayClockProvider.overrideWithValue(
              () => DateTime(2026, 12, 22, 10, 10),
            ),
            todayRepositoryProvider.overrideWithValue(
              FakeTodayRepository(
                TodayView.fromMap({
                  'day': '2026-12-22',
                  'agenda': {
                    'tasks_overdue': 2,
                    'items': [
                      {'kind': 'event', 'title': 'Poranek', 'time': '08:00'},
                      {'kind': 'event', 'title': 'Spotkanie', 'time': '15:00'},
                      {
                        'kind': 'task',
                        'title': 'Hydraulik do pieca',
                        'time': '11:00',
                      },
                      {'kind': 'task', 'title': 'Trzecie'},
                    ],
                  },
                  'shopping': {'to_buy': 8},
                  'food': {
                    'has_target': true,
                    'left_kcal': 640,
                    'line': 'Zostało 640 kcal.',
                  },
                }),
              ),
            ),
          ],
          child: MaterialApp(
            home: MediaQuery.withClampedTextScaling(
              minScaleFactor: scale,
              child: const MenuBarPopover(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dziś, wtorek 22 grudnia'), findsOneWidget);
      expect(find.text('za 50 min'), findsOneWidget);
      expect(find.text('15:00'), findsOneWidget);
      expect(find.text('Poranek'), findsNothing);
      expect(find.text('Trzecie'), findsNothing);
      expect(find.text('2 zaległe'), findsOneWidget);
      expect(find.text('640 kcal'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.byTooltip('Otwórz pełny widok'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
