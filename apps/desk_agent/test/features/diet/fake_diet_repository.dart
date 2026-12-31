import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/diet_repository.dart';

/// A diet in memory that records each write as a line ("eatPlanned p1"), for
/// the desk's diet tests.
class FakeDietRepository implements DietRepository {
  FakeDietRepository({
    this.value,
    this.error,
    List<DietOwnMeal>? own,
    List<DietMenuEntry>? menuEntries,
    List<DietTarget>? targetList,
  })  : own = own ?? [],
        menuEntries = menuEntries ?? [],
        targetList = targetList ?? [];

  DietDay? value;
  Object? error;
  final List<DietOwnMeal> own;
  final List<DietMenuEntry> menuEntries;
  final List<DietTarget> targetList;
  final calls = <String>[];

  /// The reads of the menu, apart from the writes.
  final menuReads = <String>[];
  final editArgs = <Map<String, Object?>>[];
  final drafts = <DietOwnMealDraft>[];

  /// The next write fails with this, once.
  Object? failNext;

  void _maybeFail() {
    final f = failNext;
    if (f != null) {
      failNext = null;
      throw f;
    }
  }

  @override
  Future<DietDay> day(String day) async {
    if (error != null) throw error!;
    return value!;
  }

  @override
  Future<void> editMeal(String id,
      {int? kcal,
      int? low,
      int? high,
      double? proteinG,
      String? day,
      String? time}) async {
    _maybeFail();
    calls.add('editMeal $id');
    editArgs.add({
      'kcal': kcal,
      'low': low,
      'high': high,
      'protein': proteinG,
      'time': time,
    });
  }

  @override
  Future<void> removeMeal(String id) async {
    _maybeFail();
    calls.add('removeMeal $id');
  }

  @override
  Future<DietMeal> logMeal(
      {required String name, required int kcal, String? time}) async {
    _maybeFail();
    calls.add('logMeal $name $kcal ${time ?? '-'}');
    return DietMeal(
      id: 'new-meal',
      day: '2026-12-22',
      time: time ?? '12:00',
      name: name,
      estimate: DietEstimate(kcal: kcal, low: kcal, high: kcal),
    );
  }

  @override
  Future<void> eatPlanned(String menuEntryId) async {
    _maybeFail();
    calls.add('eatPlanned $menuEntryId');
  }

  @override
  Future<DietMeal> eatOwnMeal(String ownMealId) async {
    _maybeFail();
    calls.add('eatOwnMeal $ownMealId');
    final m = own.firstWhere((o) => o.id == ownMealId);
    return DietMeal(
        id: 'eaten-$ownMealId',
        day: '2026-12-22',
        time: '12:00',
        name: m.name,
        estimate: m.estimate);
  }

  @override
  Future<List<DietMenuEntry>> menu(String from, String to) async {
    menuReads.add('$from $to');
    return [...menuEntries];
  }

  @override
  Future<DietMenuEntry> planOwnMeal(
      {required String day,
      required String slot,
      required String ownMealId}) async {
    _maybeFail();
    calls.add('planOwnMeal $day $slot $ownMealId');
    final m = own.firstWhere((o) => o.id == ownMealId);
    final e = DietMenuEntry(
      id: 'plan-$day-$slot',
      day: day,
      slot: slot,
      name: m.name,
      estimate: m.estimate,
      eaten: false,
      ownMealId: ownMealId,
    );
    menuEntries.add(e);
    return e;
  }

  @override
  Future<void> unplan(String id) async {
    _maybeFail();
    calls.add('unplan $id');
    menuEntries.removeWhere((e) => e.id == id);
  }

  @override
  Future<List<DietOwnMeal>> ownMeals() async {
    ownReads++;
    return [...own];
  }

  /// How many times the own meals were read.
  int ownReads = 0;

  @override
  Future<void> removeOwnMeal(String id) async {
    _maybeFail();
    calls.add('removeOwnMeal $id');
    own.removeWhere((o) => o.id == id);
  }

  @override
  Future<DietOwnMeal> keepOwnMeal(DietOwnMealDraft draft) async {
    _maybeFail();
    calls.add('keepOwnMeal ${draft.name}');
    drafts.add(draft);
    final m = _fromDraft('new-recipe', draft);
    own.add(m);
    return m;
  }

  @override
  Future<DietOwnMeal> editOwnMeal(String id, DietOwnMealDraft draft) async {
    _maybeFail();
    calls.add('editOwnMeal $id ${draft.name}');
    drafts.add(draft);
    final m = _fromDraft(id, draft);
    own[own.indexWhere((o) => o.id == id)] = m;
    return m;
  }

  static DietOwnMeal _fromDraft(String id, DietOwnMealDraft d) => DietOwnMeal(
        id: id,
        name: d.name,
        portion: d.portion,
        ingredients: d.ingredients,
        estimate: DietEstimate(
            kcal: d.kcal,
            low: d.low ?? d.kcal,
            high: d.high ?? d.kcal,
            proteinG: d.proteinG),
        steps: d.steps,
        tags: d.tags,
      );

  @override
  Future<List<DietTarget>> targets() async => [...targetList];

  @override
  Future<void> setTarget(
      {required int kcalMin,
      required int kcalMax,
      int? proteinMin,
      int? reserveKcal,
      String? from}) async {
    _maybeFail();
    calls.add(
        'setTarget $kcalMin-$kcalMax p${proteinMin ?? '-'} r${reserveKcal ?? '-'} ${from ?? '-'}');
  }
}

DietOwnMeal sampleOwnMeal({
  String id = 'om1',
  String name = 'Jajecznica',
  int kcal = 450,
  List<String> tags = const [],
  List<String> steps = const [],
}) =>
    DietOwnMeal(
      id: id,
      name: name,
      portion: 'talerz',
      ingredients: const [
        DietIngredient(item: 'jajka', amount: '3 szt'),
        DietIngredient(item: 'masło'),
      ],
      estimate: DietEstimate(kcal: kcal, low: kcal, high: kcal),
      steps: steps,
      tags: tags,
    );
