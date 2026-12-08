import 'package:voice_agent/features/diet/domain/diet_models.dart';

// Searching and filtering own meals as the web UI's Recipes view does
// (personal-agent ADR-API-136): every word of the query somewhere in the
// name, portion, ingredients, method or tags, Polish letters folded; every
// tag chosen carried; "bez przepisu" keeps the recipes with no method.

const _folds = {
  'ą': 'a', 'ć': 'c', 'ę': 'e', 'ł': 'l', 'ń': 'n', 'ó': 'o', 'ś': 's', 'ź': 'z', 'ż': 'z',
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'î': 'i', 'ï': 'i', 'ô': 'o', 'ö': 'o', 'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n',
};

/// Lower case with the accents taken off: "Dynię" → "dynie", "Łosoś" → "losos".
String foldPl(String s) {
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (final ch in lower.split('')) {
    out.write(_folds[ch] ?? ch);
  }
  return out.toString();
}

String _haystack(DietOwnMeal m) => foldPl([
      m.name,
      m.portion,
      for (final i in m.ingredients) '${i.item} ${i.amount}',
      ...m.steps,
      ...m.tags,
    ].join(' '));

/// The own meals the query, the tags and "bez przepisu" leave, sorted by name.
List<DietOwnMeal> filterOwnMeals(
  List<DietOwnMeal> all, {
  String query = '',
  Set<String> tags = const {},
  bool noMethod = false,
}) {
  final words = foldPl(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final out = [
    for (final m in all)
      if ((!noMethod || m.steps.isEmpty) &&
          tags.every(m.tags.contains) &&
          (words.isEmpty || words.every(_haystack(m).contains)))
        m,
  ];
  out.sort((a, b) => foldPl(a.name).compareTo(foldPl(b.name)));
  return out;
}

/// The tags of [shown] with how many of them carry each, most first; a tag
/// chosen that none carries stays, with 0, so it can be taken off.
List<(String, int)> tagCounts(List<DietOwnMeal> shown, {Set<String> chosen = const {}}) {
  final counts = <String, int>{for (final t in chosen) t: 0};
  for (final m in shown) {
    for (final t in m.tags) {
      counts[t] = (counts[t] ?? 0) + 1;
    }
  }
  final out = [for (final e in counts.entries) (e.key, e.value)];
  out.sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : foldPl(a.$1).compareTo(foldPl(b.$1)));
  return out;
}

/// Polish count words: "1 krok", "3 kroki", "8 kroków".
String plural(int n, String one, String few, String many) {
  if (n == 1) return '$n $one';
  final tens = n % 100, units = n % 10;
  if (units >= 2 && units <= 4 && (tens < 12 || tens > 14)) return '$n $few';
  return '$n $many';
}
