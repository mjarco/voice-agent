import 'package:pa_core/core/models/needs.dart';

/// What both apps say of needs, in the same words.

/// What a board says in one line; null when it says nothing yet.
String? needsLine(NeedBoard b) {
  if (b.ready) return 'masz już wszystko';
  final parts = [
    if (b.missing > 0) 'do kupienia ${b.missing}',
    if (b.waiting > 0) 'do odpowiedzi ${b.waiting}',
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// The name of what something is bought for; a planned meal with its day.
String needSubjectName(NeedSubject s) {
  final day = s.day;
  return [
    s.name.isEmpty ? 'bez nazwy' : s.name,
    if (day != null && day.length == 10)
      '(${day.substring(8)}.${day.substring(5, 7)})',
  ].join(' ');
}

/// "1 dzień", "30 dni".
String daysPl(int n) => n == 1 ? '1 dzień' : '$n dni';

/// "może masz: bateria umywalkowa, kupione 5 listopada".
String homeLine(Need n, NeedHome h) {
  final facts = [
    if (h.thing.toLowerCase() != n.text.toLowerCase()) h.thing,
    ?sinceWords(h.answer, h.since, said: h.said),
    if (h.boughtFor case final what?) 'do: $what',
  ];
  final word = switch (h.answer) {
    HomeAnswer.have => 'masz',
    HomeAnswer.maybe => 'może masz',
    HomeAnswer.gone => 'brak',
  };
  return facts.isEmpty ? word : '$word: ${facts.join(', ')}';
}

/// "kupione 5 listopada", "mówisz, że jest, od 5 listopada"; null without a
/// day.
String? sinceWords(HomeAnswer? answer, DateTime? since, {required bool said}) {
  if (since == null) return null;
  final when = dayMonthPl(since);
  return switch ((answer, said)) {
    (HomeAnswer.gone, true) => 'ostatnio było $when',
    (HomeAnswer.gone, false) => 'ostatnio kupione $when',
    (_, true) => 'mówisz, że jest, od $when',
    (_, false) => 'kupione $when',
  };
}

/// "5 listopada".
String dayMonthPl(DateTime d) => '${d.day} ${_months[d.month - 1]}';

const _months = [
  'stycznia', 'lutego', 'marca', 'kwietnia', 'maja', 'czerwca', //
  'lipca', 'sierpnia', 'września', 'października', 'listopada', 'grudnia',
];
