import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';

/// Needs in memory, which record every write. Like personal-agent, an approved
/// need is on the list when its subject is taken up or it was put in front.
class FakeNeeds implements NeedsPort {
  FakeNeeds([List<NeedBoard> boards = const []])
    : boards = {for (final b in boards) b.subject.id: b};

  final Map<String, NeedBoard> boards;
  final calls = <String>[];

  /// Thrown by every read.
  NeedsException? error;

  /// Thrown by the next write, once.
  NeedsException? failNext;

  void _write(String call) {
    calls.add(call);
    final f = failNext;
    failNext = null;
    if (f != null) throw f;
  }

  NeedBoard _keep(NeedBoard b, {bool? buying, List<Need>? needs}) {
    final on = buying ?? b.buying;
    final all = [
      for (final n in needs ?? b.needs)
        Need(
          id: n.id,
          text: n.text,
          state: n.state,
          front: n.front,
          home: n.home,
          place: n.state != NeedState.approved
              ? null
              : n.place == NeedPlace.bought
              ? NeedPlace.bought
              : on || n.front
              ? NeedPlace.list
              : NeedPlace.background,
        ),
    ];
    final missing = all
        .where(
          (n) => n.state == NeedState.approved && n.place != NeedPlace.bought,
        )
        .length;
    final waiting = all.where((n) => n.state == NeedState.proposed).length;
    return boards[b.subject.id] = NeedBoard(
      subject: b.subject,
      buying: on,
      switched: on,
      missing: missing,
      waiting: waiting,
      ready:
          missing == 0 &&
          waiting == 0 &&
          all.any((n) => n.state != NeedState.unneeded),
      needs: all,
    );
  }

  NeedBoard _holding(String needId) =>
      boards.values.firstWhere((b) => b.needs.any((n) => n.id == needId));

  @override
  Future<NeedBoard> of(NeedSubjectKind kind, String id) async {
    if (error != null) throw error!;
    return boards[id] ??
        NeedBoard(subject: NeedSubject(kind: kind, id: id, name: id));
  }

  @override
  Future<NeedBoard> add(
    NeedSubjectKind kind,
    String id,
    String text, {
    NeedState? state,
  }) async {
    _write('add:$id:$text:${state?.name ?? '-'}');
    final b = await of(kind, id);
    return _keep(
      b,
      needs: [
        for (final n in b.needs)
          if (n.text != text) n,
        Need(
          id: 'n${calls.length}',
          text: text,
          state: state ?? NeedState.approved,
        ),
      ],
    );
  }

  @override
  Future<NeedBoard> edit(
    String needId, {
    String? text,
    NeedState? state,
    bool? front,
  }) async {
    _write('edit:$needId:${text ?? '-'}:${state?.name ?? '-'}:${front ?? '-'}');
    final b = _holding(needId);
    return _keep(
      b,
      needs: [
        for (final n in b.needs)
          n.id == needId
              ? Need(
                  id: n.id,
                  text: text ?? n.text,
                  state: state ?? n.state,
                  front: front ?? n.front,
                  home: n.home,
                )
              : n,
      ],
    );
  }

  @override
  Future<NeedBoard> remove(String needId) async {
    _write('remove:$needId');
    final b = _holding(needId);
    return _keep(b, needs: [for (final n in b.needs) if (n.id != needId) n]);
  }

  @override
  Future<NeedBoard> setBuying(
    NeedSubjectKind kind,
    String id, {
    required bool on,
  }) async {
    _write('buying:$id:$on');
    return _keep(await of(kind, id), buying: on);
  }

  @override
  Future<List<NeedBoard>> background() async {
    if (error != null) throw error!;
    return [
      for (final b in boards.values)
        if (b.needs.any(_waits))
          NeedBoard(
            subject: b.subject,
            buying: b.buying,
            switched: b.switched,
            missing: b.missing,
            waiting: b.waiting,
            needs: [for (final n in b.needs) if (_waits(n)) n],
          ),
    ];
  }

  @override
  Future<void> settleName(
    String need,
    String thing, {
    required bool same,
  }) async => _write('settle:$need:$thing:$same');

  @override
  Future<void> ranOut(String thing) async => _write('ranOut:$thing');

  @override
  Future<void> undoRanOut(String thing) async => _write('undo:$thing');

  @override
  Future<void> setLife(String thing, {required int? days}) async =>
      _write('life:$thing:${days ?? 'lasting'}');

  /// What is at home; a write changes only [calls].
  List<HomeThing> things = const [];

  @override
  Future<List<HomeThing>> homeThings() async {
    if (error != null) throw error!;
    return things;
  }

  @override
  Future<void> have(String thing) async => _write('have:$thing');

  @override
  Future<void> forgetThing(String thing) async => _write('forget:$thing');

  static bool _waits(Need n) =>
      n.state == NeedState.proposed || n.place == NeedPlace.background;
}
