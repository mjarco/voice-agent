import 'package:pa_core/features/diet/domain/diet_models.dart';

/// The diet's reads and writes, the same routes the web UI uses.
abstract class DietRepository {
  Future<DietDay> day(String day);

  /// A meal corrected: only what is given changes.
  Future<void> editMeal(String id, {int? kcal, int? low, int? high, double? proteinG, String? day, String? time});

  Future<void> removeMeal(String id);

  /// A meal not on the menu nor kept as an own meal, logged by its name and
  /// kcal, at [time] (HH:MM) today or now; the meal logged.
  Future<DietMeal> logMeal({required String name, required int kcal, String? time});

  /// A planned meal logged as eaten, from the menu, now.
  Future<void> eatPlanned(String menuEntryId);

  /// An own meal logged as eaten now, with its estimate; the meal logged.
  Future<DietMeal> eatOwnMeal(String ownMealId);

  Future<List<DietMenuEntry>> menu(String from, String to);

  /// The menu entry made: an own meal placed on a day at a mealtime.
  Future<DietMenuEntry> planOwnMeal({required String day, required String slot, required String ownMealId});

  Future<void> unplan(String id);

  Future<List<DietOwnMeal>> ownMeals();

  Future<void> removeOwnMeal(String id);

  /// A new own meal (a recipe) kept; the recipe as PA keeps it.
  Future<DietOwnMeal> keepOwnMeal(DietOwnMealDraft draft);

  /// An own meal written over with [draft]; the recipe as PA keeps it.
  Future<DietOwnMeal> editOwnMeal(String id, DietOwnMealDraft draft);

  Future<List<DietTarget>> targets();

  Future<void> setTarget({required int kcalMin, required int kcalMax, int? proteinMin, int? reserveKcal, String? from});
}
