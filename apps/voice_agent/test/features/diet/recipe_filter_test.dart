import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/features/diet/domain/diet_models.dart';
import 'package:voice_agent/features/diet/domain/recipe_filter.dart';
import 'package:voice_agent/features/diet/presentation/diet_days.dart';

DietOwnMeal _meal(String id, String name, {List<String> steps = const [], List<String> tags = const [], List<String> items = const []}) =>
    DietOwnMeal(
      id: id,
      name: name,
      portion: '',
      ingredients: [for (final i in items) DietIngredient(item: i)],
      estimate: const DietEstimate(kcal: 500, low: 0, high: 0),
      steps: steps,
      tags: tags,
    );

void main() {
  group('an own meal from the API', () {
    test('reads steps and tags, a step keeps its lines', () {
      final m = DietOwnMeal.fromMap({
        'id': 'a',
        'name': 'Gulasz',
        'ingredients': [{'item': 'wołowina', 'amount': '500 g'}],
        'steps': ['Pokrój mięso.', 'Dodaj:\n- paprykę\n- cebulę'],
        'tags': ['obiad', 'wołowina'],
        'estimate': {'kcal': 640},
      });
      expect(m.steps, ['Pokrój mięso.', 'Dodaj:\n- paprykę\n- cebulę']);
      expect(m.tags, ['obiad', 'wołowina']);
    });

    test('missing or null steps and tags are empty', () {
      final missing = DietOwnMeal.fromMap({'id': 'a', 'name': 'Owsianka'});
      final nulls = DietOwnMeal.fromMap({'id': 'a', 'name': 'Owsianka', 'steps': null, 'tags': null});
      expect(missing.steps, isEmpty);
      expect(missing.tags, isEmpty);
      expect(nulls.steps, isEmpty);
      expect(nulls.tags, isEmpty);
    });

    test('a menu entry knows its own meal', () {
      expect(DietMenuEntry.fromMap({'id': 'e', 'own_meal_id': 'a'}).ownMealId, 'a');
      expect(DietMenuEntry.fromMap({'id': 'e'}).ownMealId, '');
    });
  });

  group('search', () {
    final all = [
      _meal('1', 'Zupa krem z dyni', steps: ['Upiecz dynię.'], tags: ['zupa', 'wege'], items: ['dynia']),
      _meal('2', 'Łosoś z pieca', tags: ['ryba']),
      _meal('3', 'Gulasz', steps: ['Dus 2 godziny.'], tags: ['obiad'], items: ['wołowina']),
    ];

    test('Polish letters fold both ways', () {
      expect(foldPl('Dynię ŁÓDŹ'), 'dynie lodz');
      expect(filterOwnMeals(all, query: 'dynie').map((m) => m.id), ['1']);
      expect(filterOwnMeals(all, query: 'losos').map((m) => m.id), ['2']);
      expect(filterOwnMeals(all, query: 'wolowina').map((m) => m.id), ['3']);
    });

    test('a word of a step finds the recipe; every word must match', () {
      expect(filterOwnMeals(all, query: 'upiecz').map((m) => m.id), ['1']);
      expect(filterOwnMeals(all, query: 'upiecz gulasz'), isEmpty);
    });

    test('two tags mean both; bez przepisu keeps the ones with no method', () {
      expect(filterOwnMeals(all, tags: {'zupa', 'wege'}).map((m) => m.id), ['1']);
      expect(filterOwnMeals(all, tags: {'zupa', 'obiad'}), isEmpty);
      expect(filterOwnMeals(all, noMethod: true).map((m) => m.id), ['2']);
    });

    test('sorted by name, accents folded', () {
      expect(filterOwnMeals(all).map((m) => m.name), ['Gulasz', 'Łosoś z pieca', 'Zupa krem z dyni']);
    });

    test('tag counts are of the meals shown, most first, a chosen one kept', () {
      expect(tagCounts(all), [('obiad', 1), ('ryba', 1), ('wege', 1), ('zupa', 1)]);
      expect(tagCounts([all[0]], chosen: {'ryba'}), [('wege', 1), ('zupa', 1), ('ryba', 0)]);
    });

    test('Polish count words', () {
      expect(plural(1, 'krok', 'kroki', 'kroków'), '1 krok');
      expect(plural(3, 'krok', 'kroki', 'kroków'), '3 kroki');
      expect(plural(8, 'krok', 'kroki', 'kroków'), '8 kroków');
      expect(plural(12, 'krok', 'kroki', 'kroków'), '12 kroków');
      expect(plural(22, 'krok', 'kroki', 'kroków'), '22 kroki');
    });
  });

  test('the next mealtime from now', () {
    expect(nextMealtime(DateTime(2026, 12, 8, 8)), (DateTime(2026, 12, 8), 'breakfast'));
    expect(nextMealtime(DateTime(2026, 12, 8, 13)), (DateTime(2026, 12, 8), 'lunch'));
    expect(nextMealtime(DateTime(2026, 12, 8, 19)), (DateTime(2026, 12, 8), 'dinner'));
    expect(nextMealtime(DateTime(2026, 12, 8, 22)), (DateTime(2026, 12, 9), 'breakfast'));
  });
}
