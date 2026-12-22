import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/target_screen.dart';

import 'fake_diet_repository.dart';

Widget _host(FakeDietRepository repo) => ProviderScope(
      overrides: [
        dietRepositoryProvider.overrideWithValue(repo),
        dietClockProvider.overrideWithValue(() => DateTime(2026, 12, 22, 10)),
      ],
      child: const MaterialApp(
        locale: Locale('pl'),
        supportedLocales: [Locale('pl')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: TargetScreen(),
      ),
    );

DietTarget _t(String from, int min, int max, {int? protein, int reserve = 300}) =>
    DietTarget(
        from: from,
        kcalMin: min,
        kcalMax: max,
        reserveKcal: reserve,
        proteinMin: protein);

void main() {
  testWidgets('no target says so and offers Ustaw cel', (t) async {
    await t.pumpWidget(_host(FakeDietRepository()));
    await t.pumpAndSettle();
    expect(find.textContaining('Nie masz celu'), findsOneWidget);
    expect(find.text('Ustaw cel'), findsOneWidget);
  });

  testWidgets('the one in force, later and earlier ones', (t) async {
    await t.pumpWidget(_host(FakeDietRepository(targetList: [
      _t('2027-01-01', 1600, 1900),
      _t('2026-12-01', 1800, 2200, protein: 120),
      _t('2026-11-01', 2000, 2400, reserve: 0),
    ])));
    await t.pumpAndSettle();
    expect(find.text('od wt 01.12   1800–2200 kcal'), findsOneWidget);
    expect(find.text('białko 120 g · ostrzegaj poniżej 300 kcal'),
        findsOneWidget);
    expect(find.text('Zaplanowane'), findsOneWidget);
    expect(find.text('od pt 01.01   1600–1900 kcal'), findsOneWidget);
    expect(find.text('Wcześniej'), findsOneWidget);
    expect(find.text('bez ostrzeżenia'), findsOneWidget);
  });

  testWidgets('Zmień cel sends the new one from today', (t) async {
    final repo = FakeDietRepository(
        targetList: [_t('2026-12-01', 1800, 2200, protein: 120)]);
    await t.pumpWidget(_host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('target-change')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('target-max')), '2100');
    await t.enterText(find.byKey(const Key('target-protein')), '');
    await t.tap(find.byKey(const Key('target-save')));
    await t.pumpAndSettle();
    expect(repo.calls, ['setTarget 1800-2100 p- r300 2026-12-22']);
  });

  testWidgets('a range upside down is refused', (t) async {
    final repo = FakeDietRepository();
    await t.pumpWidget(_host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('target-change')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('target-min')), '2200');
    await t.enterText(find.byKey(const Key('target-max')), '1800');
    await t.tap(find.byKey(const Key('target-save')));
    await t.pumpAndSettle();
    expect(find.text('Zakres kcal: od ≤ do'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('the day it starts can be later', (t) async {
    final repo = FakeDietRepository();
    await t.pumpWidget(_host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('target-change')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('target-max')), '2000');
    await t.tap(find.byKey(const Key('target-from')));
    await t.pumpAndSettle();
    await t.tap(find.text('28'));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('od pon 28.12'), findsOneWidget);
    await t.tap(find.byKey(const Key('target-save')));
    await t.pumpAndSettle();
    expect(repo.calls, ['setTarget 2000-2000 p- r600 2026-12-28']);
  });
}
