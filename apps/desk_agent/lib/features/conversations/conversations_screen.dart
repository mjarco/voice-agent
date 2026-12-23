import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversation_draft.dart';
import 'package:desk_agent/features/conversations/conversation_starter.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/core/shortcuts/picker_search.dart';

/// Rozmowy — the owner's recent conversations with the agent, read from
/// personal-agent (A3 D9); opening one continues it (A3 D16). A9: it also
/// starts a conversation another section asks for ([conversationRequestProvider]).
class ConversationsScreen extends ConsumerWidget {
  const ConversationsScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    // A request from another section (A9: a triage's "Porozmawiaj"): start
    // the conversation here, then open it.
    final request = ref.watch(conversationRequestProvider);
    if (request != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(conversationRequestProvider.notifier).state = null;
        ref.read(conversationStarterProvider.notifier).start(request);
      });
    }
    // A conversation another part asks to open (A15 D3: the popover's
    // answer, to go on with it here).
    final open = ref.watch(openConversationProvider);
    if (open != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Two builds in one frame queue two callbacks: open it once.
        if (!identical(ref.read(openConversationProvider), open)) return;
        ref.read(openConversationProvider.notifier).state = null;
        ref.invalidate(conversationsProvider);
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ConversationDetailScreen(conversation: open),
        ));
      });
    }
    ref.listen<StartState>(conversationStarterProvider, (_, next) {
      switch (next) {
        case Started(:final conversation):
          ref.read(conversationStarterProvider.notifier).reset();
          ref.invalidate(conversationsProvider);
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ConversationDetailScreen(conversation: conversation),
          ));
        case StartFailed(:final message):
          ref.read(conversationStarterProvider.notifier).reset();
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(message)));
        default:
      }
    });
    final starting = ref.watch(conversationStarterProvider) is Starting;

    final conversations = ref.watch(conversationsProvider);
    // ⌘N a new general conversation ("Ogólna"), the cursor in its field;
    // ⌘R read again (A24 D3). The other subjects stay in "Nowa".
    return ShortcutScope(
      newLabel: 'Nowa rozmowa',
      onNew: () async {
        final container = ProviderScope.containerOf(context, listen: false);
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              const ConversationDetailScreen.draft(draft: ConversationDraft.day),
        ));
        container.invalidate(conversationsProvider);
      },
      onRefresh: () => ref.invalidate(conversationsProvider),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Rozmowy',
          onRefresh: () => ref.invalidate(conversationsProvider),
          busy: conversations.isLoading,
          actions: const [_NewConversationButton()],
        ),
        const Divider(height: 1),
        if (starting) ...[
          const LinearProgressIndicator(),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: Text('Zaczynam rozmowę o sprawie…'),
          ),
        ],
        Expanded(
          child: conversations.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(conversationsProvider),
            ),
            data: (items) => _ConversationsBody(items: items),
          ),
        ),
      ],
      ),
    );
  }
}

/// What a new conversation is held on (A15 D1).
enum _NewOn { day, diet, matter }

/// "Nowa" in the header: a new general conversation, or one on the diet or a
/// matter.
/// It opens an empty thread; its first message starts it in personal-agent.
class _NewConversationButton extends ConsumerWidget {
  const _NewConversationButton();

  Future<void> _open(BuildContext context, WidgetRef ref, _NewOn on) async {
    final ConversationDraft? draft = switch (on) {
      _NewOn.day => ConversationDraft.day,
      _NewOn.diet => ConversationDraft.diet,
      _NewOn.matter => await showDialog<ConversationDraft>(
          context: context,
          builder: (_) => const _MatterPicker(),
        ),
    };
    if (draft == null || !context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ConversationDetailScreen.draft(draft: draft),
    ));
    ref.invalidate(conversationsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<_NewOn>(
      key: const Key('conversations-new'),
      tooltip: 'Nowa rozmowa',
      onSelected: (on) => _open(context, ref, on),
      itemBuilder: (_) => const [
        // The general conversation, about anything: PA's day subject,
        // named "Ogólna" so it does not read as about the day only (A18 D4).
        PopupMenuItem(
          key: Key('conversations-new-day'),
          value: _NewOn.day,
          child: ListTile(
            leading: Icon(Icons.chat_bubble_outline),
            title: Text('Ogólna'),
          ),
        ),
        PopupMenuItem(
          key: Key('conversations-new-diet'),
          value: _NewOn.diet,
          child: ListTile(
            leading: Icon(Icons.restaurant_outlined),
            title: Text('O jedzeniu'),
          ),
        ),
        PopupMenuItem(
          key: Key('conversations-new-matter'),
          value: _NewOn.matter,
          child: ListTile(
            leading: Icon(Icons.topic_outlined),
            title: Text('O sprawie…'),
          ),
        ),
      ],
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add, size: 18),
            SizedBox(width: 6),
            Text('Nowa'),
          ],
        ),
      ),
    );
  }
}

/// Picks the matter a new conversation is held on: the current ones but the
/// closed, with a filter by title.
class _MatterPicker extends ConsumerStatefulWidget {
  const _MatterPicker();

  @override
  ConsumerState<_MatterPicker> createState() => _MatterPickerState();
}

class _MatterPickerState extends ConsumerState<_MatterPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matters = ref.watch(conversationMattersProvider);
    return AlertDialog(
      title: const Text('Rozmowa o sprawie'),
      content: SizedBox(
        width: 440,
        height: 420,
        child: Column(
          children: [
            // ↓ to the results, Enter picks the first (A29).
            PickerSearch(
              child: TextField(
                key: const Key('matter-picker-filter'),
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Szukaj sprawy…',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matters.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(child: Text('$e')),
                data: (all) {
                  final shown = [
                    for (final m in all)
                      if (_query.isEmpty ||
                          m.title.toLowerCase().contains(_query))
                        m,
                  ];
                  if (shown.isEmpty) {
                    return const Center(child: Text('Brak spraw.'));
                  }
                  return ListView(
                    children: [
                      for (final m in shown)
                        ListTile(
                          key: Key('matter-picker-${m.id}'),
                          dense: true,
                          leading: const Icon(Icons.topic_outlined),
                          title: Text(m.title),
                          subtitle: m.nextStep.isEmpty
                              ? null
                              : Text(m.nextStep,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.of(context).pop(
                            ConversationDraft(
                              subject: UtteranceSubject.matter(m.id),
                              matterTitle: m.title,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
      ],
    );
  }
}

class _ConversationsBody extends StatelessWidget {
  const _ConversationsBody({required this.items});

  final List<Conversation> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forum_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Brak rozmów.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      // The list keys (A24 D4): Enter opens the thread. No ⌘⌫: PA keeps
      // every conversation.
      children: [
        for (final (i, c) in items.indexed)
          KeyRow(
            index: i,
            id: c.conversationId,
            onOpen: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ConversationDetailScreen(conversation: c),
              ),
            ),
            child: _ConversationCard(conversation: c),
          ),
      ],
    );
  }
}

class _ConversationCard extends StatelessWidget {
  const _ConversationCard({required this.conversation});

  final Conversation conversation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = conversation;
    final title = conversationTitle(c);
    final voice = c.channel == 'voice';
    final muted = c.status == ConversationStatus.closed;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ConversationDetailScreen(conversation: c),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(voice ? Icons.mic_none : Icons.keyboard_outlined,
                size: 20, color: theme.colorScheme.outline),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: muted ? theme.colorScheme.outline : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _meta(c),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  String _meta(Conversation c) {
    final parts = <String>[
      _when(c.lastEventAt ?? c.createdAt),
      '${c.eventCount} ${c.eventCount == 1 ? 'wiadomość' : 'wiadomości'}',
    ];
    if (c.onMatter && (c.matterTitle?.isNotEmpty ?? false)) {
      parts.add(c.matterTitle!);
    }
    if (c.status == ConversationStatus.closed) parts.add('zamknięta');
    return parts.join(' · ');
  }

  /// `HH:MM` for today, else `YYYY-MM-DD`.
  String _when(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final sameDay = l.year == now.year && l.month == now.month && l.day == now.day;
    String two(int n) => n.toString().padLeft(2, '0');
    if (sameDay) return '${two(l.hour)}:${two(l.minute)}';
    return '${l.year}-${two(l.month)}-${two(l.day)}';
  }
}
