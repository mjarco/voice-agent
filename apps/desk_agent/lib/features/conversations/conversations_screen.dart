import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/conversation_request.dart';
import 'package:desk_agent/core/day_words.dart';
import 'package:desk_agent/features/common/row_clicks.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/conversations/conversation_detail_screen.dart';
import 'package:desk_agent/features/conversations/conversation_draft.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/core/shortcuts/picker_search.dart';

/// Rozmowy — the owner's recent conversations with the agent, read from
/// personal-agent (A3 D9); opening one continues it (A3 D16). A triage's
/// talk, started here since A9, is held in the matter's page since A34 D2.
class ConversationsScreen extends ConsumerWidget {
  const ConversationsScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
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
        pushDeskPage<void>(
          context,
          ConversationPageRequest(open),
          (_) => ConversationDetailScreen(conversation: open),
        );
      });
    }
    final conversations = ref.watch(conversationsProvider);
    // ⌘N a new general conversation ("Ogólna"), the cursor in its field;
    // ⌘R read again (A24 D3). The other subjects stay in "Nowa".
    return ShortcutScope(
      newLabel: 'Nowa rozmowa',
      onNew: () async {
        final container = ProviderScope.containerOf(context, listen: false);
        await pushDeskPage<void>(
          context,
          const TalkPageRequest(),
          (_) =>
              const ConversationDetailScreen.draft(draft: ConversationDraft.day),
        );
        container.invalidate(conversationsProvider);
      },
      onRefresh: () {
        ref.invalidate(conversationsProvider);
        // The thread beside the list too.
        ref.invalidate(conversationEventsProvider);
      },
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Rozmowy',
          onRefresh: () {
            ref.invalidate(conversationsProvider);
            ref.invalidate(conversationEventsProvider);
          },
          busy: conversations.isLoading,
          actions: const [_NewConversationButton()],
        ),
        const Divider(height: 1),
        Expanded(
          child: conversations.when(
            // Keeps what it shows while it reads again (a change notice, ⌘R).
            skipLoadingOnReload: true,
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
    await pushDeskPage<void>(
      context,
      TalkPageRequest(
        matterId: draft.subject.matterId,
        matterTitle: draft.matterTitle,
        diet: draft.subject.isDiet,
      ),
      (_) => ConversationDetailScreen.draft(draft: draft),
    );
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
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: BorderRadius.circular(20),
        ),
        child: IconTheme.merge(
          data: IconThemeData(color: Theme.of(context).colorScheme.onPrimary),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: Theme.of(context).colorScheme.onPrimary),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add, size: 18),
                SizedBox(width: 6),
                Text('Nowa'),
              ],
            ),
          ),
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
            // ↓ to the results, then Enter picks one (A29).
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
                // Keeps what it shows while it reads again (a change notice, ⌘R).
                skipLoadingOnReload: true,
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

/// Which talks the list shows (Z13).
enum _Shown {
  all('Wszystkie'),
  matters('Sprawy'),
  diet('Jedzenie'),
  general('Ogólne');

  const _Shown(this.label);

  final String label;

  bool has(Conversation c) => switch (this) {
    all => true,
    matters => c.subject == 'matter',
    diet => c.subject == 'diet',
    general => c.subject != 'matter' && c.subject != 'diet',
  };
}

/// The talks by day, and beside them the chosen one (Z13): a click or the
/// arrows choose, Enter, a second click and ⌘-click open its own page. In a
/// narrow window the list alone, and a click opens.
class _ConversationsBody extends ConsumerStatefulWidget {
  const _ConversationsBody({required this.items});

  final List<Conversation> items;

  @override
  ConsumerState<_ConversationsBody> createState() => _ConversationsBodyState();
}

class _ConversationsBodyState extends ConsumerState<_ConversationsBody> {
  var _shown = _Shown.all;

  /// The talk beside the list; null until one is chosen.
  Conversation? _chosen;
  bool _wide = false;
  KeyListController? _list;
  final _clicks = RowClicks();
  Timer? _rest;

  /// A held arrow passes many rows: the one it rests on is read.
  void _cursorMoved() {
    _rest?.cancel();
    _rest = Timer(cursorRest, _showCursor);
  }

  void _showCursor() {
    _rest?.cancel();
    final id = _list?.cursorId;
    if (!mounted || id == null || id == _chosen?.conversationId) return;
    final c = widget.items.where((c) => c.conversationId == id).firstOrNull;
    if (c != null) setState(() => _chosen = c);
  }

  /// The list keys' cursor of the section, given by a part under its scope.
  void _follow(KeyListController? list) {
    if (identical(list, _list)) return;
    _list?.removeListener(_cursorMoved);
    _list = list?..addListener(_cursorMoved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow(KeyListScope.maybeOf(context));
  }

  @override
  void dispose() {
    _rest?.cancel();
    _follow(null);
    super.dispose();
  }

  /// The talk beside the list is read again when PA has more of it.
  void _talksRead(List<Conversation>? before, List<Conversation>? now) {
    final id = _chosen?.conversationId;
    if (id == null || before == null || now == null) return;
    Conversation? of(List<Conversation> l) =>
        l.where((c) => c.conversationId == id).firstOrNull;
    final was = of(before), c = of(now);
    if (was == null || c == null) return;
    if (was.eventCount != c.eventCount || was.lastEventAt != c.lastEventAt) {
      ref.invalidate(conversationEventsProvider(id));
    }
  }

  void _tap(Conversation c) {
    if (!_wide || _clicks.opens(c.conversationId)) {
      openConversationPage(context, c);
      return;
    }
    WindowKeys.take(context);
    _list?.select(c.conversationId);
    _showCursor();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      conversationsProvider,
      (before, now) => _talksRead(before?.valueOrNull, now.valueOrNull),
    );
    final items = widget.items;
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
    return LayoutBuilder(
      builder: (context, box) {
        _wide = box.maxWidth >= SignalColumns.twoFrom;
        if (!_wide) return _talks(context);
        final id = _chosen?.conversationId;
        // As the list has it now; one that left it stays as it was.
        final c =
            items.where((c) => c.conversationId == id).firstOrNull ?? _chosen;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 5, child: _talks(context)),
            Expanded(
              flex: 7,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 16, 24, 24),
                child: c == null
                    ? const Card(
                        margin: EdgeInsets.zero,
                        child: Center(child: Text('Wybierz rozmowę z listy.')),
                      )
                    : ConversationDetailScreen.beside(
                        key: ValueKey(c.conversationId),
                        conversation: c,
                        onOpen: () => openConversationPage(context, c),
                        onOpenMatter: c.onMatter
                            ? () => requestPage(
                                ref,
                                MatterPageRequest(c.matterId!),
                              )
                            : null,
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _talks(BuildContext context) {
    final shown = [
      for (final c in widget.items)
        if (_shown.has(c)) c,
    ]..sort((a, b) {
      // PA orders them by their start, the headings go by the last message.
      final at = _at(b).compareTo(_at(a));
      return at != 0 ? at : a.conversationId.compareTo(b.conversationId);
    });
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String day(Conversation c) {
      final l = _at(c);
      final d = DateTime(l.year, l.month, l.day);
      if (!d.isBefore(today)) return 'Dziś';
      return d == dayAfter(today, -1) ? 'Wczoraj' : 'Wcześniej';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SegmentedButton<_Shown>(
                key: const Key('conversations-shown'),
                showSelectedIcon: false,
                segments: [
                  for (final s in _Shown.values)
                    ButtonSegment(value: s, label: Text(s.label)),
                ],
                selected: {_shown},
                onSelectionChanged: (s) => setState(() => _shown = s.first),
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 16, 24),
            // The list keys (A24 D4): Enter opens the thread. No ⌘⌫: PA keeps
            // every conversation.
            children: [
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text('Brak takich rozmów.'),
                ),
              for (final (i, c) in shown.indexed) ...[
                if (i == 0 || day(shown[i - 1]) != day(c)) GroupHeading(day(c)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: KeyRow(
                    index: i,
                    id: c.conversationId,
                    onOpen: () => openConversationPage(context, c),
                    child: _TalkRow(
                      conversation: c,
                      today: today,
                      onTap: () => _tap(c),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

DateTime _at(Conversation c) => (c.lastEventAt ?? c.createdAt).toLocal();

class _TalkRow extends StatelessWidget {
  const _TalkRow({
    required this.conversation,
    required this.today,
    required this.onTap,
  });

  final Conversation conversation;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final line = talkLine(c);
    return SignalRow(
      title: talkName(c),
      kind: talkKind(c),
      icon: talkIcon(c),
      subtitle: line.isEmpty
          ? null
          : Text(line, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        [
          '${c.eventCount} ${c.eventCount == 1 ? 'wiadomość' : 'wiadomości'}',
          if (c.status == ConversationStatus.closed) 'zamknięta',
        ].join(' · '),
        textAlign: TextAlign.end,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      when: _when(_at(c)),
      onTap: onTap,
    );
  }

  /// The hour for today and yesterday, whose heading says the day; else the
  /// day.
  String _when(DateTime l) {
    String two(int n) => n.toString().padLeft(2, '0');
    if (!l.isBefore(dayAfter(today, -1))) {
      return '${two(l.hour)}:${two(l.minute)}';
    }
    final day = '${two(l.day)}.${two(l.month)}';
    return l.year == today.year ? day : '$day.${l.year}';
  }
}

/// Opens the thread of [c] over Rozmowy.
Future<void> openConversationPage(BuildContext context, Conversation c) =>
    pushDeskPage<void>(
      context,
      ConversationPageRequest(c),
      (_) => ConversationDetailScreen(conversation: c),
    );
