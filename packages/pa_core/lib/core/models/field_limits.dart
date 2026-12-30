/// personal-agent's limits of the fields a client writes, in Unicode code
/// points, as PA counts them (Go's `utf8.RuneCountInString`). A client that
/// stops typing at the limit never sends what PA refuses with a 400.
///
/// The Go constants are named next to each value; a change there is a change
/// here.
abstract final class PaLimits {
  /// A matter's title (`matter.MaxTitleRunes`).
  static const matterTitle = 120;

  /// A matter's keywords (`matter.MaxKeywordsRunes`).
  static const matterKeywords = 200;

  /// A matter's next step and what it waits for (`matter.MaxTextRunes`).
  static const matterText = 1000;

  /// A matter's entry (`matter.MaxEntryRunes`).
  static const matterEntry = 4000;

  /// A commitment's (routine's, task's) name (`routine.MaxNameRunes`).
  static const commitmentName = 120;

  /// A commitment's description (`routine.MaxDescriptionRunes`).
  static const commitmentDescription = 4000;

  /// A meal's or a recipe's name (`diet.MaxNameRunes`).
  static const dietName = 120;

  /// One ingredient of a recipe (`diet.MaxIngredientRunes`).
  static const dietIngredient = 80;

  /// A money movement's counterparty (`money` package, `clean(…, 120)`).
  static const movementCounterparty = 120;

  /// A money movement's note (`money` package, `clean(…, 300)`).
  static const movementNote = 300;
}
