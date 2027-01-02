/// Polish letters folded to plain ones and the case dropped, so "dzis"
/// finds "Dziś" and "zolc" finds "żółć".
String foldForSearch(String text) {
  const from = 'ąćęłńóśźżĄĆĘŁŃÓŚŹŻ';
  const to = 'acelnoszzACELNOSZZ';
  final out = StringBuffer();
  for (final ch in text.split('')) {
    final i = from.indexOf(ch);
    out.write(i < 0 ? ch : to[i]);
  }
  return out.toString().toLowerCase();
}

/// How well [text] answers [query], higher is better; null when it does not.
/// Every word of the query must be there: whole, else its letters in order
/// ("rmnt" finds "remont"). Case and Polish letters do not matter.
int? fuzzyScore(String query, String text) {
  final words = foldForSearch(query).split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  final t = foldForSearch(text);
  var score = 0;
  for (final w in words) {
    final one = _wordScore(w, t);
    if (one == null) return null;
    score += one;
  }
  return score;
}

/// [all] that answer [query] by [name], the best first and equals in their
/// order; all of them while nothing is typed. Names that hold the words only
/// as scattered letters count when no name holds them whole. The one search
/// of ⌘K and of @.
List<T> findBest<T>(Iterable<T> all, String query, String Function(T) name) {
  final words = foldForSearch(query).split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return [...all];
  final whole = <({T thing, int score, int order})>[];
  final loose = <({T thing, int score, int order})>[];
  for (final (i, thing) in all.indexed) {
    final text = name(thing);
    final score = fuzzyScore(query, text);
    if (score == null) continue;
    (words.every(foldForSearch(text).contains) ? whole : loose).add((
      thing: thing,
      score: score,
      order: i,
    ));
  }
  final found = whole.isNotEmpty ? whole : loose;
  found.sort(
    (a, b) => a.score != b.score
        ? b.score.compareTo(a.score)
        : a.order.compareTo(b.order),
  );
  return [for (final f in found) f.thing];
}

final _wordChar = RegExp('[a-z0-9]');

int? _wordScore(String w, String t) {
  bool starts(int i) => i == 0 || !_wordChar.hasMatch(t[i - 1]);
  int? best;
  for (var i = t.indexOf(w); i >= 0; i = t.indexOf(w, i + 1)) {
    if (i == 0) return 1000;
    if (starts(i)) return 800;
    best = 600;
  }
  if (best != null) return best;
  // Letters in order, the closer together the better.
  if (w.length < 2) return null;
  var at = t.indexOf(w[0]);
  while (at >= 0) {
    var last = at;
    var gaps = 0;
    for (var k = 1; k < w.length && last >= 0; k++) {
      final next = t.indexOf(w[k], last + 1);
      if (next >= 0) gaps += next - last - 1;
      last = next;
    }
    if (last < 0) break;
    // Letters scattered over a long path are no match.
    if (gaps <= w.length) {
      final s = (starts(at) ? 400 : 200) - gaps;
      if (best == null || s > best) best = s;
    }
    at = t.indexOf(w[0], at + 1);
  }
  return best;
}
