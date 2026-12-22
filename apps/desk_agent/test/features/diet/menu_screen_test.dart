import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/menu_screen.dart';

import 'fake_diet_repository.dart';

Widget _host(FakeDietRepository repo) => ProviderScope(
      overrides: [
        dietRepositoryProvider.overrideWithValue(repo),
        dietClockProvider.overrideWithValue(() => DateTime(2026, 12, 22, 10)),
      ],
      child: const MaterialApp(home: MenuScreen()),
    );

void main() {
  late FakeDietRepository repo;

  setUp(() {
    repo = FakeDietRepository(
      own: [sampleOwnMeal(), sampleOwnMeal(id: 'om2', name: 'Owsianka')],
      menuEntries: [
        DietMenuEntry(
          id: 'e1',
          day: '2026-12-22',
          slot: 'dinner',
          name: 'Jajecznica',
          estimate: const DietEstimate(kcal: 450, low: 450, high: 450),
          eaten: false,
          ownMealId: 'om1',
        ),
        DietMenuEntry(
          id: 'e2',
          day: '2026-12-22',
          slot: 'breakfast',
          name: 'Owsianka',
          estimate: const DietEstimate(kcal: 380, low: 380, high: 380),
          eaten: true,
          ownMealId: 'om2',
        ),
      ],
    );
  });

  testWidgets('a week from today, by mealtime, eaten marked', (t) async {
    await t.pumpWidget(_host(repo));
    await t.pumpAndSettle();
    expect(repo.calls, contains('menu 2026-12-22 2026-12-28'));
    expect(find.text('Dziś, wt 22.12'), findsOneWidget);
    expect(find.text('Jutro, śr 23.12'), findsOneWidget);
    expect(find.text('✓ zjedzone'), findsOneWidget);
    expect(find.text('450 kcal'), findsOneWidget);
    // Breakfast stands before dinner.
    expect(t.getTopLeft(find.text('Śniadanie')).dy,
        lessThan(t.getTopLeft(find.text('Kolacja')).dy));
  });

  testWidgets('Dodaj places an own meal at the chosen mealtime', (t) async {
    await t.pumpWidget(_host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('menu-add-2026-12-23')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('menu-add-slot')));
    await t.pumpAndSettle();
    await t.tap(find.text('Kolacja').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('own-meal-search')), 'owsian');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('own-meal-om1')), findsNothing);
    await t.tap(find.byKey(const Key('own-meal-om2')));
    await t.pumpAndSettle();
    expect(repo.calls, contains('planOwnMeal 2026-12-23 dinner om2'));
    expect(find.text('W jadłospisie: Owsianka · Kolacja'), findsOneWidget);
  });

  testWidgets('a click on an entry takes it off, asked first', (t) async {
    await t.pumpWidget(_host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('menu-entry-e1')));
    await t.pumpAndSettle();
    expect(find.text('Zdjąć z jadłospisu?'), findsOneWidget);
    await t.tap(find.byKey(const Key('menu-remove-confirm')));
    await t.pumpAndSettle();
    expect(repo.calls, contains('unplan e1'));
    expect(find.byKey(const Key('menu-entry-e1')), findsNothing);
  });

  testWidgets('an eaten entry is not taken off', (t) async {
    await t.pumpWidget(_host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('menu-entry-e2')));
    await t.pumpAndSettle();
    expect(find.text('Zdjąć z jadłospisu?'), findsNothing);
  });
}
