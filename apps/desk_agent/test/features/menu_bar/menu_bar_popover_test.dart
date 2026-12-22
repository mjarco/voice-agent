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
}
