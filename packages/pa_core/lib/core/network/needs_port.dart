import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/models/needs.dart';

/// The longest need personal-agent keeps, as a shopping item.
const needTextMaxLength = 200;

/// Port for what commitments, matters and planned meals need (ADR-CORE-167 of
/// personal-agent). In `core/` as the pages of several features show it
/// (ADR-ARCH-003); the adapter is `ApiNeeds` in `features/needs/data/`.
/// Every call throws [NeedsException]; every write answers the whole board.
abstract class NeedsPort {
  Future<NeedBoard> of(NeedSubjectKind kind, String id);

  /// A new need, or the owner's answer to the one with this text.
  Future<NeedBoard> add(
    NeedSubjectKind kind,
    String id,
    String text, {
    NeedState? state,
  });

  /// Null leaves that part as it is.
  Future<NeedBoard> edit(
    String needId, {
    String? text,
    NeedState? state,
    bool? front,
  });

  Future<NeedBoard> remove(String needId);

  /// The switch: taken up, or not.
  Future<NeedBoard> setBuying(
    NeedSubjectKind kind,
    String id, {
    required bool on,
  });

  /// What waits behind the shopping list, by what needs it.
  Future<List<NeedBoard>> background();

  /// The owner's word whether a need's name and a thing's mean one thing.
  Future<void> settleName(String need, String thing, {required bool same});

  /// The owner's word about a thing at home: it ran out, or how long such a
  /// thing lasts ([days] null: it does not get used up).
  Future<void> ranOut(String thing);

  /// Takes a mistaken [ranOut] back: what was believed before stands again.
  Future<void> undoRanOut(String thing);
  Future<void> setLife(String thing, {required int? days});

  /// Everything believed to be or to have been at home (ADR-CORE-171).
  Future<List<HomeThing>> homeThings();

  /// The owner has [thing], bought on the list or not.
  Future<void> have(String thing);

  /// Takes back a thing added by hand.
  Future<void> forgetThing(String thing);
}

class NeedsException implements Exception {
  NeedsException(this.message, {this.unsupported = false});

  /// PA's own words when it refused.
  final String message;

  /// This personal-agent is older, or has no address yet: nothing to show.
  final bool unsupported;

  @override
  String toString() => message;
}
