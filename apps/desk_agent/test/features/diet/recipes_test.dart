import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/recipe_form_screen.dart';
import 'package:desk_agent/features/diet/recipes_screen.dart';

import '../../app/keys.dart';
import 'fake_diet_repository.dart';

Widget _host(FakeDietRepository repo, Widget home) => ProviderScope(
      overrides: [
        dietRepositoryProvider.overrideWithValue(repo),
        // 10:00 on Tuesday: the next mealtime is today's second breakfast.
        dietClockProvider.overrideWithValue(() => DateTime(2026, 12, 22, 10)),
      ],
      child: MaterialApp(home: home),
    );

void main() {
  late FakeDietRepository repo;

  setUp(() {
    repo = FakeDietRepository(own: [
      sampleOwnMeal(tags: ['śniadanie', 'szybkie'], steps: ['Roztop masło', 'Wbij jajka\nmieszaj\nsól']),
      sampleOwnMeal(id: 'om2', name: 'Owsianka', kcal: 380, tags: ['śniadanie']),
      sampleOwnMeal(id: 'om3', name: 'Zupa dyniowa', kcal: 300),
    ]);
  });

  group('the method as text', () {
    test('lines inside a step go as "- " lines and come back', () {
      final steps = ['Roztop masło', 'Wbij jajka\nmieszaj\nsól'];
      final text = recipeStepsToText(steps);
      expect(text, 'Roztop masło\nWbij jajka\n- mieszaj\n- sól');
      expect(recipeTextToSteps(text), steps);
    });

    test('empty lines are dropped and a leading "- " is a step', () {
      expect(recipeTextToSteps('\n- najpierw\n\n  potem  \n'),
          ['- najpierw', 'potem']);
    });
  });

  group('Przepisy', () {
    testWidgets('search and tags narrow the list; bez przepisu too',
        (t) async {
      await t.pumpWidget(_host(repo, const RecipesScreen()));
      await t.pumpAndSettle();
      expect(find.text('3 przepisy'), findsOneWidget);
      await t.tap(find.byKey(const Key('recipes-tag-śniadanie')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('recipe-row-om3')), findsNothing);
      expect(find.text('2 przepisy'), findsOneWidget);
      await t.tap(find.byKey(const Key('recipes-no-method')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('recipe-row-om1')), findsNothing);
      expect(find.byKey(const Key('recipe-row-om2')), findsOneWidget);
      await t.tap(find.byKey(const Key('recipes-no-method')));
      await t.tap(find.byKey(const Key('recipes-tag-śniadanie')));
      await t.enterText(find.byKey(const Key('recipes-search')), 'dyni');
      await t.pumpAndSettle();
      expect(find.byKey(const Key('recipe-row-om3')), findsOneWidget);
      expect(find.byKey(const Key('recipe-row-om1')), findsNothing);
    });

    testWidgets('a recipe shows its ingredients and the method numbered',
        (t) async {
      await t.pumpWidget(_host(repo, const RecipesScreen()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('recipe-row-om1')));
      await t.pumpAndSettle();
      expect(find.text('450 kcal · talerz'), findsOneWidget);
      expect(find.text('• jajka, 3 szt'), findsOneWidget);
      expect(find.text('2.'), findsOneWidget);
      expect(find.text('Wbij jajka\n– mieszaj\n– sól'), findsOneWidget);
    });

    testWidgets('Zjedzone teraz logs it, with Cofnij', (t) async {
      await t.pumpWidget(_host(repo, const RecipeScreen(id: 'om1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('recipe-eat')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('eatOwnMeal om1'));
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls, contains('removeMeal eaten-om1'));
    });

    testWidgets('Zaplanuj on two days, one plan each, then the chips',
        (t) async {
      await t.pumpWidget(_host(repo, const RecipeScreen(id: 'om1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('recipe-plan')));
      await t.pumpAndSettle();
      // The next mealtime's day is chosen: today.
      await t.tap(find.byKey(const Key('recipe-plan-day-2026-12-24')));
      await t.pumpAndSettle();
      expect(find.text('Zaplanuj na 2 dni'), findsOneWidget);
      await t.tap(find.byKey(const Key('recipe-plan-submit')));
      await t.pumpAndSettle();
      expect(repo.calls, containsAll([
        'planOwnMeal 2026-12-22 second_breakfast om1',
        'planOwnMeal 2026-12-24 second_breakfast om1',
      ]));
      expect(find.textContaining('Zaplanowane: Jajecznica · Drugie śniadanie, dziś, czw 24.12'),
          findsOneWidget);
      expect(find.byKey(const Key('recipe-plans')), findsOneWidget);
      await t.tap(find.descendant(
          of: find.byKey(const Key('recipe-plan-plan-2026-12-24-second_breakfast')),
          matching: find.byTooltip('Zdejmij z jadłospisu')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('unplan plan-2026-12-24-second_breakfast'));
    });

    testWidgets('Usuń asks first, removes and closes the page', (t) async {
      await t.pumpWidget(_host(repo, const RecipesScreen()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('recipe-row-om3')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('recipe-remove')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('recipe-remove-confirm')));
      await t.pumpAndSettle();
      expect(repo.calls, contains('removeOwnMeal om3'));
      expect(find.byType(RecipeScreen), findsNothing);
      expect(find.byKey(const Key('recipe-row-om3')), findsNothing);
    });
  });

  group('the form', () {
    testWidgets('a diet talk beside the recipes reads them again after each '
        'answer; on a recipe it names the recipe first (A31)', (t) async {
      final specs = <ChatPanelSpec>[];
      Widget withBox(Widget home) => ChatPanelHost(
            build: (spec, {key}) {
              specs.add(spec);
              return const SizedBox(key: Key('box'));
            },
            child: home,
          );
      await t.pumpWidget(_host(repo, withBox(const RecipesScreen())));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('box')), findsOneWidget);
      final list = specs.last;
      expect(list.subject, UtteranceSubject.diet);
      expect(list.title, 'Nowy przepis z agentem');
      expect(list.leadIn, isNull);
      final reads = repo.ownReads;
      list.onAnswered!();
      await t.pumpAndSettle();
      expect(repo.ownReads, reads + 1);

      await t.pumpWidget(
          _host(repo, withBox(const RecipeScreen(id: 'om2'))));
      await t.pumpAndSettle();
      expect(specs.last.title, 'Zmiany z agentem');
      expect(specs.last.leadIn, 'Przepis „Owsianka”:');
    });

    testWidgets('↓ Enter opens a recipe, ⌘N a new one (A29)', (t) async {
      await t.pumpWidget(_host(repo, const DeskKeys(child: RecipesScreen())));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.byType(RecipeScreen), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.keyN, meta: true);
      expect(find.byType(RecipeFormScreen), findsOneWidget);
    });

    testWidgets('⌘↩ in the form saves as Zapisz does (A29)', (t) async {
      // The app's window keys hold every page; here the form under them.
      await t.pumpWidget(
          _host(repo, const DeskKeys(child: RecipeFormScreen())));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('recipe-name')), 'Placki');
      await press(t, LogicalKeyboardKey.enter, meta: true);
      // The form's own check answers, as after a click on Zapisz.
      expect(find.text('Przepis potrzebuje kcal na porcję.'), findsOneWidget);
    });

    testWidgets('a new recipe needs a name, kcal and an ingredient',
        (t) async {
      await t.pumpWidget(_host(repo, const RecipeFormScreen()));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('recipe-save')));
      await t.pumpAndSettle();
      expect(find.text('Przepis potrzebuje nazwy.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('recipe-name')), 'Placki');
      await t.enterText(find.byKey(const Key('recipe-kcal')), '500');
      await t.tap(find.byKey(const Key('recipe-save')));
      await t.pumpAndSettle();
      expect(find.text('Przepis potrzebuje co najmniej jednego składnika.'),
          findsOneWidget);
      expect(repo.calls, isEmpty);
    });

    testWidgets('a new recipe is sent whole', (t) async {
      await t.pumpWidget(_host(repo, const RecipeFormScreen()));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('recipe-name')), 'Placki');
      await t.enterText(find.byKey(const Key('recipe-portion')), '4 sztuki');
      await t.enterText(find.byKey(const Key('recipe-kcal')), '500');
      await t.enterText(find.byKey(const Key('recipe-high')), '600');
      await t.enterText(find.byKey(const Key('recipe-protein')), '12,5');
      await t.enterText(find.byKey(const Key('recipe-tags')), 'obiad, , szybkie');
      await t.enterText(find.byKey(const Key('recipe-ing-item-0')), 'mąka');
      await t.enterText(find.byKey(const Key('recipe-ing-amount-0')), '200 g');
      await t.tap(find.byKey(const Key('recipe-ing-add')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('recipe-ing-item-1')), 'jajko');
      await t.enterText(find.byKey(const Key('recipe-steps')), 'Wymieszaj\n- dokładnie\nSmaż');
      await t.tap(find.byKey(const Key('recipe-save')));
      await t.pumpAndSettle();
      expect(repo.calls, ['keepOwnMeal Placki']);
      expect(repo.drafts.single.toMap(), {
        'name': 'Placki',
        'portion': '4 sztuki',
        'ingredients': [
          {'item': 'mąka', 'amount': '200 g'},
          {'item': 'jajko'},
        ],
        'estimate': {'kcal': 500, 'kcal_low': 500, 'kcal_high': 600, 'protein_g': 12.5},
        'steps': ['Wymieszaj\ndokładnie', 'Smaż'],
        'tags': ['obiad', 'szybkie'],
      });
    });

    testWidgets('a name already kept is refused, as the web does', (t) async {
      await t.pumpWidget(_host(repo, const RecipeFormScreen()));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('recipe-name')), 'owsianka ');
      await t.enterText(find.byKey(const Key('recipe-kcal')), '300');
      await t.enterText(find.byKey(const Key('recipe-ing-item-0')), 'płatki');
      await t.tap(find.byKey(const Key('recipe-save')));
      await t.pumpAndSettle();
      expect(find.textContaining('Przepis „Owsianka” już jest'), findsOneWidget);
      expect(repo.calls, isEmpty);
    });

    testWidgets('an edit keeps what it was given and is sent by id',
        (t) async {
      await t.pumpWidget(_host(repo, RecipeFormScreen(edit: repo.own.first)));
      await t.pumpAndSettle();
      expect(find.text('Wbij jajka\n- mieszaj\n- sól', findRichText: false),
          findsNothing); // in a field, not a Text
      expect(t.widget<TextField>(find.byKey(const Key('recipe-steps'))).controller!.text,
          'Roztop masło\nWbij jajka\n- mieszaj\n- sól');
      await t.enterText(find.byKey(const Key('recipe-kcal')), '480');
      await t.tap(find.byKey(const Key('recipe-save')));
      await t.pumpAndSettle();
      expect(repo.calls, ['editOwnMeal om1 Jajecznica']);
      final d = repo.drafts.single;
      expect(d.kcal, 480);
      expect(d.steps, ['Roztop masło', 'Wbij jajka\nmieszaj\nsól']);
      expect(d.tags, ['śniadanie', 'szybkie']);
      expect(d.ingredients.map((i) => i.label), ['jajka, 3 szt', 'masło']);
    });

    testWidgets('the range must hold the kcal', (t) async {
      await t.pumpWidget(_host(repo, RecipeFormScreen(edit: repo.own.first)));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('recipe-low')), '500');
      await t.tap(find.byKey(const Key('recipe-save')));
      await t.pumpAndSettle();
      expect(find.text('Zakres kcal musi obejmować kcal na porcję.'), findsOneWidget);
    });
  });

  test('a draft with no range sends kcal alone', () {
    const d = DietOwnMealDraft(
        name: 'x', kcal: 100, ingredients: [DietIngredient(item: 'a')]);
    expect(d.toMap()['estimate'], {'kcal': 100});
  });
}
