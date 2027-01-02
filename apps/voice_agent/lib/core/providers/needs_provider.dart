import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:voice_agent/core/providers/pa_changes_provider.dart';

/// What commitments, matters and planned meals need (personal-agent's
/// ADR-CORE-167): core port, feature-owned adapter, bound by the app. In core
/// because a task, a matter, the menu and Shopping all show it. Null without a
/// binding: nothing is shown.
final needsPortProvider = Provider<NeedsPort?>((ref) => null);

typedef NeedKey = ({NeedSubjectKind kind, String id});

const _areas = ['shopping', 'matters', 'commitments', 'diet'];

/// What one thing needs; null from an older personal-agent, which has no
/// needs.
final needBoardProvider = FutureProvider.autoDispose
    .family<NeedBoard?, NeedKey>((ref, key) async {
      final port = ref.watch(needsPortProvider);
      rereadOnChange(ref, _areas);
      try {
        return await port?.of(key.kind, key.id);
      } on NeedsException catch (e) {
        if (e.unsupported) return null;
        rethrow;
      }
    });

/// What waits behind the shopping list; empty from an older personal-agent.
final needBackgroundProvider = FutureProvider.autoDispose<List<NeedBoard>>((
  ref,
) async {
  final port = ref.watch(needsPortProvider);
  rereadOnChange(ref, _areas);
  try {
    return await port?.background() ?? const [];
  } on NeedsException catch (e) {
    if (e.unsupported) return const [];
    rethrow;
  }
});

/// What is believed to be at home, for the owner to check; null from an older
/// personal-agent, which has no such list.
final homeThingsProvider = FutureProvider.autoDispose<List<HomeThing>?>((
  ref,
) async {
  final port = ref.watch(needsPortProvider);
  rereadOnChange(ref, _areas);
  try {
    return await port?.homeThings();
  } on NeedsException catch (e) {
    if (e.unsupported) return null;
    rethrow;
  }
});
