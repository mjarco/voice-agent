import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/words/fuzzy_search.dart';
import 'package:pa_core/core/words/need_words.dart';

/// The parts of the view of what is at home, in the order of checking: the
/// unsure ones first.
enum HomeGroup {
  maybe('Może masz'),
  have('Masz'),
  unread('Jeszcze nie ocenione'),
  gone('Brak');

  const HomeGroup(this.title);

  final String title;
}

HomeGroup homeGroupOf(HomeThing t) => switch (t.home?.answer) {
  HomeAnswer.maybe => HomeGroup.maybe,
  HomeAnswer.have => HomeGroup.have,
  HomeAnswer.gone => HomeGroup.gone,
  null => HomeGroup.unread,
};

/// [things] that answer [query] by their name or a name taken for them, by
/// group. With no query, those whose time ends soonest stand first.
List<(HomeGroup, List<HomeThing>)> homeGroups(
  List<HomeThing> things,
  String query,
) {
  final far = DateTime(9999);
  final found = findBest(
    query.trim().isEmpty
        ? ([...things]..sort((a, b) {
            final by = (a.until ?? far).compareTo(b.until ?? far);
            return by != 0 ? by : a.name.compareTo(b.name);
          }))
        : things,
    query,
    (t) => [t.name, for (final n in t.names) n.name].join(' · '),
  );
  return [
    for (final g in HomeGroup.values)
      if (found.where((t) => homeGroupOf(t) == g).toList() case final mine
          when mine.isNotEmpty)
        (g, mine),
  ];
}

/// Whether [name] is on the list already, as typed.
bool knowsThing(List<HomeThing> things, String name) {
  // With the Polish letters: "lód" is not "lod" for personal-agent either.
  final key = name.trim().toLowerCase();
  return things.any((t) => t.name.toLowerCase() == key);
}

/// Why a thing is believed to be there: "kupione 28 grudnia · starcza na 8
/// dni, do 5 stycznia".
String homeThingLine(HomeThing t) {
  final home = t.home;
  final until = t.until;
  return [
    ?sinceWords(home?.answer, t.since, said: t.said),
    // Ran out before anybody said how long it lasts: no days.
    if (home == null || home.days == 0)
      'nie wiadomo, na ile starcza'
    else if (home.days case final days?)
      home.answer == HomeAnswer.gone || until == null
          ? 'zwykle starcza na ${daysPl(days)}'
          : 'starcza na ${daysPl(days)}, do ${dayMonthPl(until)}'
    else
      'nie zużywa się',
    if (home?.boughtFor case final what?) 'czeka na: $what',
  ].join(' · ');
}

/// "to samo co: mleko; może też: śmietanka"; null when no other name is taken
/// for it.
String? homeNamesLine(HomeThing t) {
  String of({required bool doubt}) => [
    for (final n in t.names)
      if (n.doubt == doubt) n.name,
  ].join(', ');
  final (same, doubt) = (of(doubt: false), of(doubt: true));
  final parts = [
    if (same.isNotEmpty) 'to samo co: $same',
    if (doubt.isNotEmpty) 'może to samo co: $doubt',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
