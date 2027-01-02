import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:voice_agent/core/providers/pa_changes_provider.dart';

/// Reads every link that stands now in the owner's texts (personal-agent's
/// ADR-CORE-170); bound by the app. Null without a binding: no links.
typedef ReadMentions = Future<List<Mention>> Function();

final readMentionsProvider = Provider<ReadMentions?>((ref) => null);

/// Opens a file of the owner's tree by its path; the files feature owns its
/// page and the app binds it. Null without a binding.
typedef OpenTreeFile =
    void Function(BuildContext context, WidgetRef ref, String path);

final openTreeFileProvider = Provider<OpenTreeFile?>((ref) => null);

/// One read for both directions and every page. Links are written in
/// desk-agent; the phone shows and opens them.
final mentionsProvider = FutureProvider.autoDispose<List<Mention>>((ref) async {
  final read = ref.watch(readMentionsProvider);
  rereadOnChange(ref, const [
    'mentions', 'matters', 'commitments', 'diet', 'pins', 'shopping', //
    'files',
  ]);
  return await read?.call() ?? const [];
});

/// The links in the texts of a thing.
final mentionsOfProvider = Provider.autoDispose
    .family<List<Mention>, MentionRef>(
      (ref, source) => [
        for (final m in ref.watch(mentionsProvider).valueOrNull ?? const [])
          if (m.source == source) m,
      ],
    );

/// The links that open a thing.
final mentionedInProvider = Provider.autoDispose
    .family<List<Mention>, MentionRef>(
      (ref, target) => [
        for (final m in ref.watch(mentionsProvider).valueOrNull ?? const [])
          if (m.target == target) m,
      ],
    );

/// Opens the page of [target] over this one, so Back returns here. A shopping
/// item has no page: its tab opens.
void openMention(BuildContext context, WidgetRef ref, MentionRef target) {
  final id = Uri.encodeComponent(target.id);
  final route = switch (target.kind) {
    MentionRef.matter => '/matter/$id',
    MentionRef.commitment => '/routine/$id',
    MentionRef.recipe => '/diet/own-meals/$id',
    MentionRef.pin => '/pins/$id',
    MentionRef.conversation => '/conversation/$id',
    _ => null,
  };
  if (route != null) {
    context.push(route);
    return;
  }
  switch (target.kind) {
    case MentionRef.file:
      ref.read(openTreeFileProvider)?.call(context, ref, target.id);
    case MentionRef.shopping:
      final router = GoRouter.of(context);
      // A file's page stands over the routes, and would stay over the tab.
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((r) => r.settings is Page || r.isFirst);
      router.go('/shopping');
  }
}
