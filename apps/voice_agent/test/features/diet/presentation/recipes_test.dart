import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:voice_agent/features/diet/domain/diet_models.dart';
import 'package:voice_agent/features/diet/domain/diet_repository.dart';
import 'package:voice_agent/features/diet/presentation/diet_days.dart';
import 'package:voice_agent/features/diet/presentation/diet_providers.dart';
import 'package:voice_agent/features/diet/presentation/own_meals_screen.dart';
import 'package:voice_agent/features/diet/presentation/recipe_plan_panel.dart';
import 'package:voice_agent/features/diet/presentation/recipe_screen.dart';

/// Own meals and a menu in memory; plans made and taken off recorded.
class _Diet implements DietRepository {
  _Diet(this.own);

  final List<DietOwnMeal> own;
  final menuEntries = <DietMenuEntry>[];
  final planned = <String>[];
  final unplanned = <String>[];
  final refuse = <String>{};

  @override
  Future<List<DietOwnMeal>> ownMeals() async => own;

  @override
  Future<List<DietMenuEntry>> menu(String from, String to) async => List.of(menuEntries);

  @override
  Future<DietMenuEntry> planOwnMeal({required String day, required String slot, required String ownMealId}) async {
    if (refuse.contains(day)) throw DietException('pełny dzień');
    final m = own.firstWhere((o) => o.id == ownMealId);
    final e = DietMenuEntry(
      id: 'entry-${planned.length + 1}',
      day: day,
      slot: slot,
      name: m.name,
      estimate: m.estimate,
      eaten: false,
      ownMealId: ownMealId,
    );
    planned.add('$day $slot');
    menuEntries.add(e);
    return e;
  }

  @override
  Future<void> unplan(String id) async {
    unplanned.add(id);
    menuEntries.removeWhere((e) => e.id == id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

const _gulasz = DietOwnMeal(
  id: 'g',
  name: 'Gulasz',
  portion: '1 talerz',
  ingredients: [DietIngredient(item: 'wołowina', amount: '500 g')],
  estimate: DietEstimate(kcal: 640, low: 580, high: 700),
  steps: ['Pokrój mięso w kostkę.', 'Dodaj:\n- paprykę\n- cebulę'],
  tags: ['obiad', 'wołowina'],
);

const _zupa = DietOwnMeal(
  id: 'z',
  name: 'Zupa krem z dyni',
  portion: '',
  ingredients: [DietIngredient(item: 'dynia', amount: '1 kg')],
  estimate: DietEstimate(kcal: 300, low: 0, high: 0),
  steps: ['Upiecz dynię.'],
  tags: ['zupa', 'wege', 'obiad'],
);

const _losos = DietOwnMeal(
  id: 'l',
  name: 'Łosoś z pieca',
  portion: '',
  ingredients: [],
  estimate: DietEstimate(kcal: 520, low: 0, high: 0),
  tags: ['ryba'],
);

Future<void> _pumpList(WidgetTester tester, _Diet diet) async {
  final router = GoRouter(
    initialLocation: '/diet/own-meals',
    routes: [
      GoRoute(
        path: '/diet/own-meals',
        builder: (_, _) => const OwnMealsScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => RecipeScreen(id: s.pathParameters['id']!, initial: s.extra as DietOwnMeal?),
          ),
        ],
      ),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [dietRepositoryProvider.overrideWithValue(diet)],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

Finder _row(String id) => find.byKey(Key('own-meal-$id'));

void main() {
  group('Przepisy', () {
    testWidgets('a word of a step finds the recipe, Polish letters or not', (tester) async {
      await _pumpList(tester, _Diet([_gulasz, _zupa, _losos]));
      expect(find.text('3 przepisy'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('recipe-search')), 'upiecz');
      await tester.pumpAndSettle();
      expect(_row('z'), findsOneWidget);
      expect(_row('g'), findsNothing);
      expect(find.text('1 z 3 przepisów'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('recipe-search')), 'losos');
      await tester.pumpAndSettle();
      expect(_row('l'), findsOneWidget);
      expect(_row('z'), findsNothing);
    });

    testWidgets('tag chips count the recipes shown; two tags mean both', (tester) async {
      await _pumpList(tester, _Diet([_gulasz, _zupa, _losos]));
      expect(find.text('obiad 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-tag-obiad')));
      await tester.pumpAndSettle();
      expect(_row('l'), findsNothing);
      expect(find.text('zupa 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-tag-zupa')));
      await tester.pumpAndSettle();
      expect(_row('z'), findsOneWidget);
      expect(_row('g'), findsNothing);

      await tester.tap(find.byKey(const Key('recipe-clear')));
      await tester.pumpAndSettle();
      expect(_row('g'), findsOneWidget);
      expect(_row('l'), findsOneWidget);
    });

    testWidgets('bez przepisu keeps the recipes with no method', (tester) async {
      await _pumpList(tester, _Diet([_gulasz, _zupa, _losos]));
      expect(find.text('bez przepisu 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-no-method')));
      await tester.pumpAndSettle();
      expect(_row('l'), findsOneWidget);
      expect(_row('g'), findsNothing);
    });

    testWidgets('a tap opens the recipe: ingredients, the method numbered, a step its lines', (tester) async {
      await _pumpList(tester, _Diet([_gulasz, _zupa, _losos]));

      await tester.tap(_row('g'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-page')), findsOneWidget);
      expect(find.text('640 (580–700) kcal · porcja: 1 talerz'), findsOneWidget);
      expect(find.text('wołowina'), findsWidgets);
      expect(find.text('500 g'), findsOneWidget);
      expect(find.text('Pokrój mięso w kostkę.'), findsOneWidget);
      expect(find.text('Dodaj:\n- paprykę\n- cebulę'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('a recipe with no method says how to ask for one', (tester) async {
      await _pumpList(tester, _Diet([_gulasz, _zupa, _losos]));

      await tester.tap(_row('l'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recipe-no-method')), findsOneWidget);
      expect(find.textContaining('dopisz przepis do Łosoś z pieca'), findsOneWidget);
    });
  });

  group('Zaplanuj', () {
    Future<void> pumpPanel(WidgetTester tester, _Diet diet, DateTime now) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [dietRepositoryProvider.overrideWithValue(diet)],
        child: MaterialApp(
          home: Scaffold(body: RecipePlanPanel(meal: _gulasz, onEat: () {}, now: () => now)),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-plan-open')));
      await tester.pumpAndSettle();
    }

    final now = DateTime(2026, 12, 8, 13);
    String day(int i) => dayKey(DateTime(2026, 12, 8 + i));
    Finder chip(int i) => find.byKey(Key('recipe-plan-day-${day(i)}'));

    testWidgets('proposes the next mealtime: today at lunch', (tester) async {
      await pumpPanel(tester, _Diet([_gulasz]), now);
      expect(tester.widget<FilterChip>(chip(0)).selected, isTrue);
      expect(tester.widget<FilterChip>(chip(1)).selected, isFalse);
      expect(find.text('Obiad'), findsOneWidget);
      expect(find.text('dziś'), findsOneWidget);
      expect(find.text('jutro'), findsOneWidget);
    });

    testWidgets('after 21:00 tomorrow at breakfast', (tester) async {
      await pumpPanel(tester, _Diet([_gulasz]), DateTime(2026, 12, 8, 22));
      expect(tester.widget<FilterChip>(chip(1)).selected, isTrue);
      expect(find.text('Śniadanie'), findsOneWidget);
    });

    testWidgets('three days make three plans; one Cofnij takes them all off', (tester) async {
      final diet = _Diet([_gulasz]);
      await pumpPanel(tester, diet, now);

      await tester.tap(chip(2));
      await tester.tap(chip(4));
      await tester.pumpAndSettle();
      expect(find.text('Zaplanuj na 3 dni'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-plan-submit')));
      await tester.pumpAndSettle();
      expect(diet.planned, ['${day(0)} lunch', '${day(2)} lunch', '${day(4)} lunch']);
      expect(find.textContaining('Zaplanowane: Gulasz · Obiad, dziś,'), findsOneWidget);
      expect(find.byKey(const Key('recipe-plans')), findsOneWidget);
      expect(find.text('dziś, Obiad'), findsOneWidget);

      await tester.tap(find.text('Cofnij'));
      await tester.pumpAndSettle();
      expect(diet.unplanned, ['entry-1', 'entry-2', 'entry-3']);
      expect(find.byKey(const Key('recipe-plans')), findsNothing);
    });

    testWidgets("Cofnij after a second plan takes off the second plan's days", (tester) async {
      // On the Pixel (D8) the snackbars queued: the Cofnij shown was an
      // earlier plan's, whose days were already off.
      final diet = _Diet([_gulasz]);
      await pumpPanel(tester, diet, now);
      await tester.tap(find.byKey(const Key('recipe-plan-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Zdejmij z jadłospisu'));
      await tester.pumpAndSettle();
      expect(diet.unplanned, ['entry-1']);

      await tester.tap(find.byKey(const Key('recipe-plan-open')));
      await tester.pumpAndSettle();
      await tester.tap(chip(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('recipe-plan-submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('dziś, jutro'), findsOneWidget);

      await tester.tap(find.text('Cofnij'));
      await tester.pumpAndSettle();
      expect(diet.unplanned, ['entry-1', 'entry-2', 'entry-3']);
      expect(diet.menuEntries, isEmpty);
    });

    testWidgets('no day chosen: the button is off', (tester) async {
      await pumpPanel(tester, _Diet([_gulasz]), now);
      await tester.tap(chip(0));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('recipe-plan-submit'))).onPressed, isNull);
    });

    testWidgets('a refusal names its day; the other days are planned', (tester) async {
      final diet = _Diet([_gulasz])..refuse.add(day(1));
      await pumpPanel(tester, diet, now);
      await tester.tap(chip(1));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('recipe-plan-submit')));
      await tester.pumpAndSettle();
      expect(diet.planned, ['${day(0)} lunch']);
      expect(find.textContaining('Nie zaplanowane: jutro: pełny dzień'), findsOneWidget);
    });

    testWidgets("a coming plan's remove takes it off", (tester) async {
      final diet = _Diet([_gulasz]);
      diet.menuEntries.add(DietMenuEntry(
        id: 'old', day: day(3), slot: 'dinner', name: 'Gulasz',
        estimate: _gulasz.estimate, eaten: false, ownMealId: 'g',
      ));
      await pumpPanel(tester, diet, now);
      expect(find.byKey(const Key('recipe-plan-old')), findsOneWidget);

      await tester.tap(find.byTooltip('Zdejmij z jadłospisu'));
      await tester.pumpAndSettle();
      expect(diet.unplanned, ['old']);
    });
  });
}
