import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/diet_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/diet/diet_days.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';

import 'fake_diet_repository.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
import '../../app/keys.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

final _day = DietDay.fromMap({
  'day': '2026-12-22',
  'target': {
    'from': '2026-12-01',
    'kcal_min': 1800,
    'kcal_max': 2200,
    'reserve_kcal': 200,
  },
  'meals': [
    {
      'id': 'm1',
      'day': '2026-12-22',
      'time': '08:30',
      'name': 'Owsianka',
      'estimate': {'kcal': 420},
    },
    {
      'id': 'm2',
      'day': '2026-12-22',
      'time': '13:00',
      'name': 'Kurczak z ryżem',
      'estimate': {'kcal': 650, 'kcal_low': 600, 'kcal_high': 700},
    },
  ],
  'eaten': {'kcal': 1070},
  'left_kcal': 1130,
  'warning': '',
  'planned': [
    {
      'id': 'p1',
      'day': '2026-12-22',
      'slot': 'dinner',
      'name': 'Sałatka',
      'estimate': {'kcal': 300},
    },
  ],
});

Future<Widget> _host({
  required String? apiBaseUrl,
  required DietRepository repo,
}) async {
  SharedPreferences.setMockInitialValues(
      apiBaseUrl == null ? {} : {'pa_api_base_url': apiBaseUrl});
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      dietRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp(
      home: const DeskKeys(child: Scaffold(body: DietScreen())),
      routes: {'/x': (_) => const SizedBox()},
    ),
  );
}

/// Eating a plan logs a meal: the day read after it has one more.
class _EatsPlans extends FakeDietRepository {
  _EatsPlans() : super(value: _day);

  @override
  Future<void> eatPlanned(String menuEntryId) async {
    await super.eatPlanned(menuEntryId);
    value = DietDay.fromMap({
      'day': '2026-12-22',
      'meals': [
        for (final m in value!.meals)
          {'id': m.id, 'day': m.day, 'time': m.time, 'name': m.name,
            'estimate': {'kcal': m.estimate.kcal}},
        {'id': 'm3', 'day': '2026-12-22', 'time': '19:00', 'name': 'Sałatka',
          'estimate': {'kcal': 300}},
      ],
      'eaten': {'kcal': 1370},
      'warning': '',
      'planned': [],
    });
  }
}

void main() {
  group('the list keys (A24 D4)', () {
    testWidgets('⌘⌫ removes a meal; Cofnij logs it again with its estimate',
        (t) async {
      final repo = FakeDietRepository(value: _day);
      await t.pumpWidget(
          await _host(apiBaseUrl: 'http://host:8898/api/v1', repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.backspace, meta: true);
      expect(repo.calls, ['removeMeal m2']);
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls,
          ['removeMeal m2', 'logMeal Kurczak z ryżem 650 13:00', 'editMeal new-meal']);
      expect(repo.editArgs.last['low'], 600);
      expect(repo.editArgs.last['high'], 700);
    });

    testWidgets('Space eats a planned meal; Cofnij removes the meal logged',
        (t) async {
      final repo = _EatsPlans();
      await t.pumpWidget(
          await _host(apiBaseUrl: 'http://host:8898/api/v1', repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowUp);
      await press(t, LogicalKeyboardKey.space);
      expect(repo.calls, ['eatPlanned p1']);
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls, ['eatPlanned p1', 'removeMeal m3']);
    });

    testWidgets('Enter on a meal opens its correction', (t) async {
      await t.pumpWidget(await _host(
          apiBaseUrl: 'http://host:8898/api/v1',
          repo: FakeDietRepository(value: _day)));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(AlertDialog), findsOneWidget);
    });
  });

  testWidgets('unconfigured shows the connect prompt, not the day', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakeDietRepository(value: _day),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Owsianka'), findsNothing);
  });

  testWidgets('configured renders eaten, planned and the target', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeDietRepository(value: _day),
    ));
    await t.pumpAndSettle();
    expect(find.text('Zostało'), findsOneWidget);
    expect(find.text('1130 kcal'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Zostało 1130 kcal')), findsOneWidget);
    expect(find.textContaining('Cel: 1800–2200 kcal'), findsOneWidget);
    expect(find.text('Owsianka'), findsOneWidget);
    expect(find.text('420 kcal'), findsOneWidget);
    expect(find.text('Sałatka'), findsOneWidget);
    expect(find.text('zaplanowane · kolacja'), findsOneWidget);
    expect(find.text('300 kcal'), findsOneWidget);
    // Eaten, now, planned.
    double y(Finder f) => t.getTopLeft(f).dy;
    final now = y(find.byKey(const Key('diet-now')));
    expect(y(find.text('Kurczak z ryżem')), lessThan(now));
    expect(y(find.text('Sałatka')), greaterThan(now));
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeDietRepository(error: DietException('Brak sieci')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });

  group('writes (A13 D1)', () {
    late FakeDietRepository repo;

    setUp(() {
      repo = FakeDietRepository(value: _day, own: [sampleOwnMeal()]);
    });

    Future<void> open(WidgetTester t) async {
      await t.pumpWidget(
          await _host(apiBaseUrl: 'http://host:8898/api/v1', repo: repo));
      await t.pumpAndSettle();
    }

    testWidgets('Zjedzone on a planned meal logs it from the menu', (t) async {
      await open(t);
      await t.tap(find.byKey(const Key('diet-eat-p1')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('eatPlanned p1'));
      expect(find.text('Zapisane: Sałatka'), findsOneWidget);
    });

    testWidgets('Z własnych picks an own meal and offers Cofnij', (t) async {
      await open(t);
      await t.ensureVisible(find.byKey(const Key('diet-eat-own')));
      await t.tap(find.byKey(const Key('diet-eat-own')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('own-meal-om1')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('eatOwnMeal om1'));
      expect(find.text('Zapisane: Jajecznica · 450 kcal'), findsOneWidget);
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls, contains('removeMeal eaten-om1'));
    });

    testWidgets('⌘N "Dodaj posiłek": the typed text finds an own meal, Enter '
        'eats it with Cofnij (A30)', (t) async {
      await open(t);
      await press(t, LogicalKeyboardKey.keyN, meta: true);
      expect(find.byKey(const Key('add-meal-dialog')), findsOneWidget);
      await t.enterText(find.byKey(const Key('own-meal-search')), 'jaje');
      await t.pumpAndSettle();
      expect(find.text('Inny: jaje'), findsOneWidget);
      // The row Enter picks is marked.
      expect(t.widget<ListTile>(find.byKey(const Key('own-meal-om1'))).selected,
          isTrue);
      expect(
          t.widget<ListTile>(find.byKey(const Key('own-meal-other'))).selected,
          isFalse);
      await press(t, LogicalKeyboardKey.enter);
      expect(repo.calls, contains('eatOwnMeal om1'));
      expect(find.text('Zapisane: Jajecznica · 450 kcal'), findsOneWidget);
    });

    testWidgets('⌘N then Enter with nothing typed logs nothing (A30)',
        (t) async {
      await open(t);
      await press(t, LogicalKeyboardKey.keyN, meta: true);
      await press(t, LogicalKeyboardKey.enter);
      expect(repo.calls, isEmpty);
      expect(find.byKey(const Key('add-meal-dialog')), findsOneWidget);
    });

    testWidgets('⌘N with a name no own meal has: Enter opens the form with '
        'the name, the cursor in kcal (A30)', (t) async {
      await open(t);
      await press(t, LogicalKeyboardKey.keyN, meta: true);
      await t.enterText(find.byKey(const Key('own-meal-search')), 'Pączek');
      await t.pumpAndSettle();
      expect(find.byKey(const Key('own-meal-om1')), findsNothing);
      await press(t, LogicalKeyboardKey.enter);
      final name = t.widget<TextField>(find.byKey(const Key('log-meal-name')));
      expect(name.controller!.text, 'Pączek');
      final kcal = t.widget<EditableText>(find.descendant(
          of: find.byKey(const Key('log-meal-kcal')),
          matching: find.byType(EditableText)));
      expect(kcal.focusNode.hasFocus, isTrue);
      await t.enterText(find.byKey(const Key('log-meal-kcal')), '300');
      await t.tap(find.byKey(const Key('log-meal-save')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('logMeal Pączek 300 -'));
    });

    testWidgets('⌘N, ↓ to the "Inny" row picked with Enter (A30)', (t) async {
      await open(t);
      await press(t, LogicalKeyboardKey.keyN, meta: true);
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byKey(const Key('log-meal-name')), findsOneWidget);
    });

    testWidgets('Inny posiłek needs a name and kcal, then logs it', (t) async {
      await open(t);
      await t.ensureVisible(find.byKey(const Key('diet-log-other')));
      await t.tap(find.byKey(const Key('diet-log-other')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('log-meal-save')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('log-meal-error')), findsOneWidget);
      await t.enterText(find.byKey(const Key('log-meal-name')), 'Pączek');
      await t.enterText(find.byKey(const Key('log-meal-kcal')), '300');
      await t.enterText(find.byKey(const Key('log-meal-time')), '9:15');
      await t.tap(find.byKey(const Key('log-meal-save')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('logMeal Pączek 300 09:15'));
      expect(find.textContaining('Zapisane: Pączek'), findsOneWidget);
    });

    testWidgets('a click on a meal corrects only what changed', (t) async {
      await open(t);
      await t.tap(find.byKey(const Key('diet-meal-m2')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('correction-time')), '14:10');
      await t.tap(find.byKey(const Key('correction-save')));
      await t.pumpAndSettle();
      expect(repo.calls, ['editMeal m2']);
      expect(repo.editArgs.single,
          {'kcal': null, 'low': null, 'high': null, 'protein': null, 'time': '14:10'});
    });

    testWidgets('the correction sends kcal and keeps the range unsent',
        (t) async {
      await open(t);
      await t.tap(find.byKey(const Key('diet-meal-m1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('correction-kcal')), '500');
      await t.tap(find.byKey(const Key('correction-save')));
      await t.pumpAndSettle();
      expect(repo.editArgs.single['kcal'], 500);
      expect(repo.editArgs.single['low'], isNull);
      expect(repo.editArgs.single['time'], isNull);
    });

    testWidgets('an unchanged correction sends nothing', (t) async {
      await open(t);
      await t.tap(find.byKey(const Key('diet-meal-m1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('correction-save')));
      await t.pumpAndSettle();
      expect(repo.calls, isEmpty);
    });

    testWidgets('Usuń in the correction removes the meal', (t) async {
      await open(t);
      await t.tap(find.byKey(const Key('diet-meal-m1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('correction-remove')));
      await t.pumpAndSettle();
      expect(repo.calls, ['removeMeal m1']);
    });

    testWidgets('a failed write says so', (t) async {
      await open(t);
      repo.failNext = DietException('menu entry p1 is already eaten');
      await t.tap(find.byKey(const Key('diet-eat-p1')));
      await t.pumpAndSettle();
      expect(find.textContaining('Nie zapisano: menu entry p1'), findsOneWidget);
    });
  });

  testWidgets('wide: what is left stands beside the meals, with tomorrow from '
      'the menu, which opens Jadłospis', (t) async {
    t.view.physicalSize = const Size(1300, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final now = DateTime.now();
    final tomorrow = dayKey(DateTime(now.year, now.month, now.day + 1));
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeDietRepository(value: _day, menuEntries: [
        DietMenuEntry(
          id: 'e9',
          day: tomorrow,
          slot: 'lunch',
          name: 'Leczo',
          estimate: const DietEstimate(kcal: 510, low: 510, high: 510),
          eaten: false,
        ),
      ]),
    ));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.byKey(const Key('diet-line'))).dx,
        greaterThan(t.getTopRight(find.text('Owsianka')).dx));
    expect(find.text('obiad · 510 kcal'), findsOneWidget);
    await t.tap(find.byKey(const Key('diet-tomorrow')));
    await t.pumpAndSettle();
    expect(find.text('Jadłospis'), findsWidgets);
    expect(find.byKey(const Key('menu-entry-e9')), findsOneWidget);
  });

  group('a meal picked while the window crosses two columns is stored (D11)',
      () {
    for (final (from, to) in [(1300.0, 800.0), (800.0, 1300.0)]) {
      testWidgets('$from to $to', (t) async {
        t.view.physicalSize = Size(from, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final repo = FakeDietRepository(value: _day, own: [sampleOwnMeal()]);
        await t.pumpWidget(
            await _host(apiBaseUrl: 'http://host:8898/api/v1', repo: repo));
        await t.pumpAndSettle();
        Future<void> cross(double width) async {
          t.view.physicalSize = Size(width, 900);
          await t.pumpAndSettle();
        }

        await t.tap(find.byKey(const Key('diet-eat-own')));
        await t.pumpAndSettle();
        await cross(to);
        await t.tap(find.byKey(const Key('own-meal-om1')));
        await t.pumpAndSettle();
        expect(repo.calls, ['eatOwnMeal om1']);
        expect(find.text('Zapisane: Jajecznica · 450 kcal'), findsOneWidget);

        await cross(from);
        await t.tap(find.byKey(const Key('diet-log-other')));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const Key('log-meal-name')), 'Pączek');
        await t.enterText(find.byKey(const Key('log-meal-kcal')), '300');
        await cross(to);
        await t.tap(find.byKey(const Key('log-meal-save')));
        await t.pumpAndSettle();
        expect(repo.calls.last, 'logMeal Pączek 300 -');
        expect(find.textContaining('Zapisane: Pączek'), findsOneWidget);
      });
    }

    testWidgets('a correction whose meal left the list meanwhile', (t) async {
      final repo = FakeDietRepository(value: _day);
      await t.pumpWidget(
          await _host(apiBaseUrl: 'http://host:8898/api/v1', repo: repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('diet-meal-m1')));
      await t.pumpAndSettle();
      repo.value = DietDay.fromMap({'day': '2026-12-22'});
      ProviderScope.containerOf(t.element(find.byType(DietScreen)))
          .invalidate(dietDayProvider);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('diet-meal-m1')), findsNothing);
      await t.enterText(find.byKey(const Key('correction-kcal')), '500');
      await t.tap(find.byKey(const Key('correction-save')));
      await t.pumpAndSettle();
      expect(repo.calls, ['editMeal m1']);
      expect(t.takeException(), isNull);
    });
  });
}
