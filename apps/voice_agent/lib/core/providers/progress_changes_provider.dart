import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/progress_port.dart';

/// Counts the sentences "co się ruszyło" kept or taken back (ADR-ARCH-008):
/// Dziś, a commitment and a matter show what moved and read themselves again
/// on a change, also one undone from the snackbar after its page is gone.
///
/// Producer: `core/widgets/progress.dart` and the triage's answer.
final progressChangesProvider = StateProvider<int>((ref) => 0);

/// What was said and saved on a commitment, newest first; null when it
/// cannot be read or personal-agent is older, so the page shows no field.
final commitmentProgressProvider = FutureProvider.autoDispose
    .family<List<ProgressEntry>?, String>((ref, routineId) async {
      ref.watch(progressChangesProvider);
      try {
        return await ref.watch(progressPortProvider).history(routineId);
      } on ProgressException {
        return null;
      }
    });

/// Whether personal-agent takes "To się ruszyło" on a triage: false only when
/// it is older and has no such route, so the button is not shown there.
final progressKnownProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    await ref.watch(progressPortProvider).moved(days: 1);
    return true;
  } on ProgressException catch (e) {
    return !e.unsupported;
  }
});

/// The button that writes speech into a text field. In core, as every field
/// of the app may show it and features do not import each other; the
/// recording feature owns the microphone and the app binds its button
/// (ADR-AUDIO-018). Null without a binding: the field is typed only.
///
/// `start` begins at once, for a field opened by its microphone; `onBusy`
/// tells when words are on their way.
typedef DictationButtonBuilder =
    Widget Function({
      required ValueChanged<String> onText,
      bool start,
      ValueChanged<bool>? onBusy,
    });

final dictationButtonProvider = Provider<DictationButtonBuilder?>(
  (ref) => null,
);
