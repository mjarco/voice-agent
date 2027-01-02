import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/features/needs/data/api_needs.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/changes/pa_changes_provider.dart';

/// What commitments, matters and planned meals need (personal-agent's
/// ADR-CORE-167). In core because Agenda, Sprawy, Jedzenie and Zakupy all show
/// it, and features do not import each other.
final deskNeedsPortProvider = Provider<NeedsPort>((ref) {
  return ApiNeeds(ref.watch(apiClientProvider));
});

typedef NeedKey = ({NeedSubjectKind kind, String id});

const _areas = [
  PaArea.shopping,
  PaArea.matters,
  PaArea.commitments,
  PaArea.diet,
];

/// What one thing needs; null from an older personal-agent, which has no
/// needs: nothing is shown then.
final needBoardProvider = FutureProvider.autoDispose
    .family<NeedBoard?, NeedKey>((ref, key) async {
      watchAreas(ref, _areas);
      try {
        return await ref.watch(deskNeedsPortProvider).of(key.kind, key.id);
      } on NeedsException catch (e) {
        if (e.unsupported) return null;
        rethrow;
      }
    });

/// What waits behind the shopping list; empty from an older personal-agent.
final needBackgroundProvider = FutureProvider.autoDispose<List<NeedBoard>>((
  ref,
) async {
  watchAreas(ref, _areas);
  try {
    return await ref.watch(deskNeedsPortProvider).background();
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
  watchAreas(ref, _areas);
  try {
    return await ref.watch(deskNeedsPortProvider).homeThings();
  } on NeedsException catch (e) {
    if (e.unsupported) return null;
    rethrow;
  }
});
