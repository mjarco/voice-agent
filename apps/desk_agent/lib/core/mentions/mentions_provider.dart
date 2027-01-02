import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:pa_core/features/mentions/data/api_mentions.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';

final apiMentionsProvider = Provider<ApiMentions>(
  (ref) => ApiMentions(ref.watch(apiClientProvider)),
);

const _areas = [
  PaArea.mentions,
  PaArea.matters,
  PaArea.commitments,
  PaArea.diet,
  PaArea.pins,
  PaArea.shopping,
  PaArea.files,
];

/// Every link that stands now (personal-agent's ADR-CORE-170): one read for
/// both directions and every page. Empty from an older personal-agent.
final mentionsProvider = FutureProvider<List<Mention>>((ref) {
  watchAreas(ref, _areas);
  return ref.watch(apiMentionsProvider).all();
});

/// What @ offers, files left out.
final mentionTargetsProvider = FutureProvider<List<MentionRef>>((ref) {
  watchAreas(ref, const [PaArea.matters, PaArea.commitments, PaArea.diet]);
  return ref.watch(apiMentionsProvider).targets();
});

/// The links in the texts of a thing.
final mentionsOfProvider = Provider.family<List<Mention>, MentionRef>(
  (ref, source) => [
    for (final m
        in ref.watch(mentionsProvider).valueOrNull ?? const <Mention>[])
      if (m.source == source) m,
  ],
);

/// The links that open a thing.
final mentionedInProvider = Provider.family<List<Mention>, MentionRef>(
  (ref, target) => [
    for (final m
        in ref.watch(mentionsProvider).valueOrNull ?? const <Mention>[])
      if (m.target == target) m,
  ],
);

/// What @ offers, files too; null from a personal-agent without links.
final mentionOffersProvider = Provider<List<MentionRef>?>((ref) {
  final things = ref.watch(mentionTargetsProvider).valueOrNull ?? const [];
  if (things.isEmpty) return null;
  return [
    ...things,
    for (final f
        in ref.watch(matterFilesProvider).valueOrNull ?? const <TreeFile>[])
      MentionRef(MentionRef.file, f.path, mentionFileName(f.path)),
  ];
});

/// A file's name without the ending of a note.
String mentionFileName(String path) {
  final name = baseTreeName(path);
  return isMarkdownName(name) ? name.substring(0, name.lastIndexOf('.')) : name;
}

/// What a kind is called where its name alone would not tell.
String mentionKindPl(String kind) => switch (kind) {
  MentionRef.matter => 'Sprawa',
  MentionRef.commitment => 'Zadanie',
  MentionRef.recipe => 'Przepis',
  MentionRef.file => 'Plik',
  MentionRef.pin => 'Pinezka',
  MentionRef.shopping => 'Zakupy',
  MentionRef.conversation => 'Rozmowa',
  _ => '',
};

/// Opens the page of [target]; a pin and a shopping item have none, so their
/// section opens.
void openMention(WidgetRef ref, MentionRef target) {
  final request = switch (target.kind) {
    MentionRef.matter => MatterPageRequest(target.id),
    MentionRef.commitment => RoutinePageRequest(target.id),
    MentionRef.recipe => RecipePageRequest(target.id),
    MentionRef.file => FilePageRequest(target.id),
    MentionRef.conversation => ConversationByIdPageRequest(target.id),
    _ => null,
  };
  if (request != null) return requestPage(ref, request);
  switch (target.kind) {
    case MentionRef.pin:
      selectSection(ref, DeskSection.pinezki);
    case MentionRef.shopping:
      selectSection(ref, DeskSection.zakupy);
  }
}

final _href = RegExp(r'^pa:([a-z]+)/([A-Za-z0-9_-]+)$');

/// The thing a markdown link opens, `pa:matter/…`; null for another link.
MentionRef? mentionOfHref(String href) => switch (_href.firstMatch(href)) {
  final m? => MentionRef(m[1]!, m[2]!),
  null => null,
};
