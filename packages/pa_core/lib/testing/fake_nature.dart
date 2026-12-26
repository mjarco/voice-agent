import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/network/nature_port.dart';

/// An in-memory [NaturePort] for the tests of both apps: it records each write
/// as a line in [calls] and throws [error] from every call when set.
class FakeNature implements NaturePort {
  final calls = <String>[];

  /// How many times the words were asked for.
  int asked = 0;
  NatureException? error;

  @override
  Future<Nature?> say(
    NatureSubject subject,
    String id, {
    String? kind,
    String? importance,
    Map<String, String>? details,
  }) async {
    if (error != null) throw error!;
    calls.add(
      [
        subject.name,
        id,
        if (kind != null) 'kind=$kind',
        if (importance != null) 'importance=$importance',
        if (details != null) '$details',
      ].join(' '),
    );
    return Nature(kind: kind ?? '', kindBy: 'owner');
  }

  @override
  Future<NatureWords> words() async {
    asked++;
    if (error != null) throw error!;
    return natureWordsForTests;
  }
}

const natureWordsForTests = NatureWords(
  kinds: [
    KindWord('deadline', 'Termin', [
      NatureField(key: 'demanded_by', label: 'Kto wymaga?'),
      NatureField(key: 'missing', label: 'Czego brakuje?'),
    ]),
    KindWord('errand', 'Do załatwienia', [
      NatureField(key: 'occasion', label: 'Przy jakiej okazji?'),
    ]),
    KindWord('idea', 'Pomysł', [
      NatureField(key: 'smallest_try', label: 'Najmniejsza próba?'),
    ]),
    KindWord('ongoing', 'W toku', [
      NatureField(key: 'works_when', label: 'Po czym poznasz, że działa?'),
    ]),
  ],
  importances: [('high', 'Ważne'), ('normal', 'Zwykłe'), ('low', 'Mało ważne')],
);
