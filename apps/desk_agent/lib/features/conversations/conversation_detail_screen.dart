import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/models/agent_action.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';
import 'package:uuid/uuid.dart';

import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/core/desk_messenger.dart';
import 'package:desk_agent/core/diet_writes.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/pin_writer_provider.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/meal_action_card.dart';
import 'package:desk_agent/features/common/mention_text.dart';
import 'package:desk_agent/features/common/message_text.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/shopping_proposal_card.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/conversations/conversation_chat_controller.dart';
import 'package:desk_agent/features/conversations/conversation_draft.dart';
import 'package:desk_agent/features/conversations/conversation_proposals_controller.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/conversations/pin_message_dialog.dart';
import 'package:desk_agent/features/common/mentionable.dart';

/// The turns of one conversation, read from personal-agent, with a compose bar
/// to continue it: the message streams to the agent and the reply lands as a
/// new turn (A3 D13 read-only, D16 interactive). A shopping proposal the
/// conversation made stands as a card under its reply, with accept and skip
/// (A12 D3); a meal a reply logged stands as a card under it, with Popraw and
/// Cofnij (A13 D6). Pushed in the section's area beside the rail (A18 D1), so it carries its own AppBar. A15 D1: opened as a [ConversationDraft], it is a new
/// conversation whose first message starts it in personal-agent.
class ConversationDetailScreen extends ConsumerStatefulWidget {
  const ConversationDetailScreen({
    super.key,
    required Conversation this.conversation,
  }) : draft = null,
       panel = null,
       onOpen = null,
       onOpenMatter = null;

  /// The thread beside Rozmowy's list (Z13): a card with the talk's name,
  /// [onOpen] for its own page and, in a matter, [onOpenMatter]. The field
  /// waits for a click or ⌘L, so the arrows stay the list's.
  const ConversationDetailScreen.beside({
    super.key,
    required Conversation this.conversation,
    required VoidCallback this.onOpen,
    this.onOpenMatter,
  }) : draft = null,
       panel = null;

  /// A new conversation on [draft]'s subject, started by its first message.
  const ConversationDetailScreen.draft({
    super.key,
    required ConversationDraft this.draft,
  }) : conversation = null,
       panel = null,
       onOpen = null,
       onOpenMatter = null;

  /// The thread as a box inside a page (A28 D7): a new conversation on
  /// [panel]'s subject, or the conversation it names to go on with (A34
  /// D2), with a small header instead of the page's bar; the field does not
  /// take the cursor when the page opens.
  ConversationDetailScreen.panel({super.key, required ChatPanelSpec this.panel})
    : conversation = panel.conversation,
      draft = panel.conversation != null
          ? null
          : ConversationDraft(
              subject: panel.subject,
              matterTitle: panel.matterTitle,
            ),
      onOpen = null,
      onOpenMatter = null;

  final Conversation? conversation;
  final ConversationDraft? draft;
  final ChatPanelSpec? panel;

  /// Set when the thread stands beside the list.
  final VoidCallback? onOpen;
  final VoidCallback? onOpenMatter;

  bool get beside => onOpen != null;
  bool get embedded => panel != null || beside;

  @override
  ConsumerState<ConversationDetailScreen> createState() =>
      _ConversationDetailScreenState();
}

class _ConversationDetailScreenState
    extends ConsumerState<ConversationDetailScreen> {
  /// A talk PA holds keeps its unsent text over this widget's life; a box
  /// of a page and a draft have their own.
  late final bool _ownText =
      widget.panel?.text == null &&
      (widget.conversation == null || widget.panel != null);
  late final TextEditingController _input =
      widget.panel?.text ??
      (_ownText
          ? TextEditingController()
          : ref.read(talkTextProvider(widget.conversation!.conversationId)));
  final _scroll = ScrollController();

  /// The field keeps the cursor after a send or a stop, so the owner types on
  /// (A15 D5).
  final _focus = FocusNode();

  /// The thread's shortcut scope, whose list is the history (A33).
  final _scopeKey = GlobalKey<ShortcutScopeState>();

  /// ↑ in the empty field: the cursor to the newest message (A33). The
  /// thread scrolls to its end first, where the newest message is built.
  /// False when there is no message yet.
  bool _intoHistory() {
    final list = _scopeKey.currentState?.list;
    if (list == null || !list.hasRows) return false;
    _focus.unfocus();
    list.clearCursor();
    if (_scroll.hasClients &&
        _scroll.position.pixels < _scroll.position.maxScrollExtent) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) list.move(-1);
      });
    } else {
      list.move(-1);
    }
    return true;
  }

  /// The field back (a click, ⌘L, a stop): the cursor leaves the history,
  /// so no message stays framed and ↑ starts again at the newest (A33).
  void _onFieldFocus() {
    if (_focus.hasFocus) _scopeKey.currentState?.list.clearCursor();
  }

  /// The session the turns go into: the conversation's, or a fresh one.
  late final String _sessionId =
      widget.conversation?.sessionId ?? const Uuid().v4();

  late final UtteranceSubject _subject = widget.conversation != null
      ? subjectOf(widget.conversation!)
      : widget.draft!.subject;

  /// The send controller's key, fixed for the screen's life.
  late final String _key =
      widget.conversation?.conversationId ?? 'new:$_sessionId';

  /// The conversation's id; null for a draft until PA answers its first turn.
  late String? _id = widget.conversation?.conversationId;

  /// A draft's first message, its title once sent.
  String? _first;

  /// Agent messages pinned in this sitting (A14 D3). PA's pins are the
  /// record; a reopened thread starts empty, as the phone's.
  final Set<String> _pinned = {};

  /// Messages whose pin flow runs (its dialog open too), so a second click
  /// starts none.
  final Set<String> _flows = {};

  /// Messages waiting for PA (the proposal, the save): their button spins.
  final Set<String> _pinning = {};

  @override
  void initState() {
    super.initState();
    _input; // read while the ref is alive, for dispose
    _focus.addListener(_onFieldFocus);
    // A draft may come with its first line written (A23): the cursor after
    // it, so the owner types on.
    final text = widget.draft?.text ?? '';
    if (text.isNotEmpty) {
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    // A send that failed while another talk was shown is told now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final send = ref.read(conversationChatControllerProvider(_key));
      if (send is ChatSendError) _tellError(send.message);
    });
    // A box that opens with its first line (A34 D2: a triage's talk) sends
    // it at once, as the owner would.
    final first = widget.panel?.firstMessage;
    if (first != null && first.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _input.text = first;
        _send();
        widget.panel?.onFirstSent?.call();
      });
    }
  }

  @override
  void dispose() {
    if (_ownText) _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _tellError(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
    // After every view of this talk has heard it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(conversationChatControllerProvider(_key).notifier).errorTold();
    });
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    // Nothing goes while an answer is being written: the words stay.
    if (ref.read(conversationChatControllerProvider(_key)) is ChatSending) {
      return;
    }
    _input.clear();
    // Where the words go when this view is gone: the talk's own text.
    final conversation = widget.conversation?.conversationId;
    final kept = conversation == null
        ? null
        : ref.read(talkTextProvider(conversation));
    final pageText = widget.panel?.text;
    // The page's lead-in goes before the first message only (A31).
    final leadIn = _first == null && widget.conversation == null
        ? widget.panel?.leadIn
        : null;
    _first ??= text.trim();
    ref
        .read(conversationChatControllerProvider(_key).notifier)
        .sendTo(
          sessionId: _sessionId,
          subject: _subject,
          text: leadIn == null ? text : '$leadIn $text',
          typed: text,
          giveBack: (pending) {
            // The page's lead-in comes off, so a resend does not carry it
            // twice (A31).
            final field = _ownText && mounted ? _input : pageText ?? kept;
            if (field == null) return;
            giveTextBack(
              field,
              leadIn != null && pending.startsWith('$leadIn ')
                  ? pending.substring(leadIn.length + 1)
                  : pending,
            );
          },
        );
    _focus.requestFocus();
    _scrollToBottom();
  }

  void _stop() {
    _focus.requestFocus();
    ref
        .read(conversationChatControllerProvider(_key).notifier)
        .stop(
          onStopped: () {
            final id = _id;
            if (mounted && id != null) {
              ref.invalidate(conversationEventsProvider(id));
            }
          },
        );
  }

  bool _centredTitle(ThemeData theme) =>
      theme.appBarTheme.centerTitle ??
      (theme.platform == TargetPlatform.macOS ||
          theme.platform == TargetPlatform.iOS);

  String get _title {
    final c = widget.conversation;
    if (c != null) return conversationTitle(c);
    return _first ?? 'Nowa rozmowa';
  }

  String get _subjectLine {
    final c = widget.conversation;
    if (c != null) return conversationSubjectLine(c);
    return subjectLine(
      subject: _subject,
      matterTitle: widget.draft!.matterTitle,
    );
  }

  /// Pins an agent's message: PA proposes a name, the owner confirms it, PA
  /// copies the message into the pin (`POST /pins` {conversation_id,
  /// event_id, name}).
  Future<void> _pin(ConversationEvent event) async {
    final id = event.eventId;
    if (_pinned.contains(id) || !_flows.add(id)) return;
    try {
      await _pinFlow(event);
    } finally {
      _flows.remove(id);
    }
  }

  Future<void> _pinFlow(ConversationEvent event) async {
    setState(() => _pinning.add(event.eventId));
    final writer = ref.read(deskPinWriterProvider);
    final messenger = ScaffoldMessenger.of(context);
    var proposal = '';
    try {
      proposal = (await writer.suggestPin(
        event.conversationId,
        event.eventId,
      )).name;
    } catch (_) {
      // No proposal: the owner types the name.
    }
    if (!mounted) return;
    setState(() => _pinning.remove(event.eventId));
    final name = await showDialog<String>(
      context: context,
      builder: (_) => PinMessageDialog(proposal: proposal),
    );
    if (!mounted || name == null) return;
    setState(() => _pinning.add(event.eventId));
    try {
      final created = await writer.createPin(
        PinCreateRequest(
          conversationId: event.conversationId,
          eventId: event.eventId,
          name: name,
        ),
      );
      if (!mounted) return;
      setState(() {
        _pinning.remove(event.eventId);
        _pinned.add(event.eventId);
      });
      final navigator = Navigator.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Przypięto jako „${created.pin.pinName}”'),
            persist: false,
            action: SnackBarAction(
              label: 'Pinezki',
              onPressed: () {
                if (ref.read(unsavedEditProvider) != null) {
                  // A page under this one has unsaved edits: it says so.
                  selectSection(ref, DeskSection.pinezki);
                  return;
                }
                ref.read(selectedSectionProvider.notifier).state =
                    DeskSection.pinezki;
                navigator.popUntil((route) => route.isFirst);
              },
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() => _pinning.remove(event.eventId));
      final reason = e is PinsException ? e.message : '$e';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Nie przypięto: $reason')));
    }
  }

  @override
  Widget build(BuildContext context) => OpeningWatch(
    kind: OpenedKind.conversation,
    // As a box in a page it is the page that is open; a new one counts once
    // PA has it. Beside the list a talk read for a moment is opened too.
    id: widget.panel != null ? null : _id,
    child: _thread(context),
  );

  Widget _thread(BuildContext context) {
    final id = _id;
    final AsyncValue<List<ConversationEvent>> events = id == null
        ? const AsyncData([])
        : ref.watch(conversationEventsProvider(id));
    final send = ref.watch(conversationChatControllerProvider(_key));
    final proposals = id == null
        ? const <ShoppingProposalRow>[]
        : ref.watch(conversationProposalsControllerProvider(id));

    // New turns or a change in the send state scroll the list to the newest.
    if (id != null) {
      // Not while the cursor reads the history (A33): the place stays.
      ref.listen(conversationEventsProvider(id), (_, _) {
        if (_scopeKey.currentState?.list.current == null) _scrollToBottom();
      });
    }
    ref.listen(conversationChatControllerProvider(_key), (prev, next) {
      // A box in a page: the page reads what the answer may have changed.
      if (prev is ChatSending && next is ChatIdle) {
        widget.panel?.onAnswered?.call();
      }
      // A reply that logged a meal changed the diet: Jedzenie and Dziś read
      // it again (A13 D6).
      if (prev is ChatSending &&
          next is ChatIdle &&
          mealsLogged(
            ref
                .read(conversationChatControllerProvider(_key).notifier)
                .lastActions,
          ).isNotEmpty) {
        ref.read(dietWritesProvider.notifier).state++;
      }
      // A draft's first answer names the conversation: read its turns now.
      if (_id == null && next is ChatIdle) {
        final named = ref
            .read(conversationChatControllerProvider(_key).notifier)
            .conversationId;
        if (named != null) {
          setState(() => _id = named);
          // The tab holds the conversation now, not an empty draft: its
          // name, a restart and ⇧⌘T open the thread (review of Z2, finding 2).
          if (renameDeskPage(context, ConversationByIdPageRequest(named))) {
            ref.read(sectionPagesProvider).renamed();
          }
        }
      }
      if (next is ChatStopped) {
        // A draft's stopped first message was never its title.
        if (_id == null) _first = null;
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text('Zatrzymane. Wiadomość wróciła do pola.'),
            ),
          );
      }
      if (next is ChatSendError) {
        // A draft's first message that did not go starts it again, lead-in
        // and all (A31).
        if (_id == null) _first = null;
        _tellError(next.message);
      }
    });

    final sending = send is ChatSending;
    final theme = Theme.of(context);
    void refresh() {
      if (id == null) return;
      ref.invalidate(conversationEventsProvider(id));
      ref.read(conversationProposalsControllerProvider(id).notifier).load();
    }

    final body = Column(
      children: [
        Expanded(
          child: events.when(
            // Keeps what it shows while it reads again (a change notice, ⌘R).
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () {
                if (id != null) {
                  ref.invalidate(conversationEventsProvider(id));
                }
              },
            ),
            data: (turns) => _Turns(
              turns: turns,
              send: send,
              controller: _scroll,
              fresh: id == null,
              hint: widget.panel?.hint,
              compact: widget.embedded,
              proposals: proposals,
              onAnswer: id == null
                  ? null
                  : (pid, {required accept}) => ref
                        .read(
                          conversationProposalsControllerProvider(id).notifier,
                        )
                        .answer(pid, accept: accept),
              actionsOf: ref
                  .read(conversationChatControllerProvider(_key).notifier)
                  .actionsOf,
              pinned: _pinned,
              pinning: _pinning,
              onPin: _pin,
              // The history is a list for the keys in the thread's own
              // page; a box in a page leaves the arrows to the page (A33).
              keys: !widget.embedded,
            ),
          ),
        ),
        AboveMessages(
          child: _Composer(
          controller: _input,
          focus: _focus,
          sending: sending,
          onSend: _send,
          onStop: _stop,
          autofocus: !widget.embedded,
          onUpWhenEmpty: widget.embedded ? null : _intoHistory,
        ),
        ),
      ],
    );
    String? lastAnswer() {
      final turns = events.valueOrNull ?? const <ConversationEvent>[];
      for (final t in turns.reversed) {
        if (t.role == EventRole.agent) {
          return messageForCopy(t.content, markdown: true);
        }
      }
      return null;
    }

    if (widget.beside) {
      final c = widget.conversation!;
      return ShortcutScope(
        stopAnswer: () {
          if (!sending) return false;
          _stop();
          return true;
        },
        onFocusField: _focus.requestFocus,
        lastAnswer: lastAnswer,
        child: Card(
          key: const Key('talk-beside'),
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Icon(
                      talkIcon(c),
                      size: 20,
                      color: kindColor(context, talkKind(c)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            talkName(c),
                            key: const Key('talk-beside-name'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(
                            talkLine(c),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (widget.onOpenMatter case final open?)
                      TextButton.icon(
                        key: const Key('talk-open-matter'),
                        onPressed: open,
                        icon: const Icon(Icons.topic_outlined, size: 18),
                        label: const Text('Otwórz sprawę'),
                      ),
                    IconButton(
                      key: const Key('talk-open'),
                      tooltip: 'Na całą stronę (Enter)',
                      onPressed: widget.onOpen,
                      icon: const Icon(Icons.open_in_full, size: 18),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    final panel = widget.panel;
    if (panel != null) {
      // A box in a page (A28 D7): Esc stops its answer, ⌘⇧C copies it, ⌘L
      // puts the cursor in its field where the page has no field of its
      // own; ⌘R and ⌘N stay the page's.
      return ShortcutScope(
        stopAnswer: () {
          if (!sending) return false;
          _stop();
          return true;
        },
        onFocusField: panel.takesFocusKey ? _focus.requestFocus : null,
        lastAnswer: lastAnswer,
        child: Card(
          key: const Key('chat-panel'),
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                dense: true,
                leading: const Icon(Icons.forum_outlined),
                title: Text(panel.title),
                subtitle: Text(
                  _first == null && widget.conversation == null
                      ? _subjectLine
                      : '$_subjectLine · $_title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                // A past talk shown in the box (A34 D2): back to a new one.
                trailing: widget.conversation != null && panel.onNewTalk != null
                    ? TextButton.icon(
                        key: const Key('chat-panel-new'),
                        onPressed: panel.onNewTalk,
                        icon: const Icon(Icons.add_comment_outlined, size: 18),
                        label: const Text('Nowa rozmowa'),
                      )
                    : null,
              ),
              const Divider(height: 1),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    return ShortcutScope(
      key: _scopeKey,
      // The history by keys (A33): the cursor enters at the newest message,
      // and ↓ past it or Esc gives the field back.
      listFromEnd: true,
      leaveList: _focus.requestFocus,
      // Esc stops an answer in flight, as the stop button does; with none,
      // Esc goes back from the thread (A24 D1).
      stopAnswer: () {
        if (!sending) return false;
        _stop();
        return true;
      },
      // ⌘L the cursor to the field, ⌘R read again, ⌘⇧C the agent's last
      // answer as its copy button gives it (A24 D3).
      onFocusField: _focus.requestFocus,
      onRefresh: id == null ? null : refresh,
      lastAnswer: lastAnswer,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            // Under a centred title (macOS) the subject line is centred too.
            crossAxisAlignment: _centredTitle(theme)
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                _subjectLine,
                key: const Key('conversation-subject'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Odśwież',
              icon: events.isLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              onPressed: events.isLoading || id == null ? null : refresh,
            ),
          ],
        ),
        body: body,
      ),
    );
  }
}

class _Turns extends StatelessWidget {
  const _Turns({
    required this.turns,
    required this.send,
    required this.controller,
    this.fresh = false,
    this.hint,
    this.compact = false,
    this.proposals = const [],
    this.onAnswer,
    this.actionsOf,
    this.pinned = const {},
    this.pinning = const {},
    this.onPin,
    this.keys = false,
  });

  /// Each message is a row of the list keys (A33): ↑ ↓ go through the
  /// history, ⌘C copies the message, Tab its buttons.
  final bool keys;

  final List<ConversationEvent> turns;
  final ChatSendState send;
  final ScrollController controller;
  final List<ShoppingProposalRow> proposals;
  final void Function(String id, {required bool accept})? onAnswer;

  /// The actions of a reply, for the meal cards under it.
  final List<AgentAction> Function(String eventId)? actionsOf;

  /// A conversation not started yet: the empty list invites a first message.
  final bool fresh;

  /// The invitation of a box in a page, instead of the plain one.
  final String? hint;

  /// A box in a page: narrower margins.
  final bool compact;
  final Set<String> pinned;
  final Set<String> pinning;
  final void Function(ConversationEvent event)? onPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = send;
    if (turns.isEmpty && current is! ChatSending) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            fresh ? hint ?? 'Napisz pierwszą wiadomość.' : 'Brak wiadomości.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ),
      );
    }
    final cards = proposalsByAnchor(turns, proposals);
    return ListView(
      controller: controller,
      padding: compact
          ? const EdgeInsets.fromLTRB(12, 8, 12, 8)
          : const EdgeInsets.fromLTRB(24, 16, 24, 16),
      children: [
        for (final (i, t) in turns.indexed)
          _row(
            i,
            t,
            [
          _Bubble(
            mine: t.role == EventRole.user,
            text: t.content,
            conversationId: t.conversationId,
            time: _time(t.occurredAt ?? t.receivedAt),
            copyKey: Key('copy-message-${t.eventId}'),
            pin: t.role == EventRole.agent && onPin != null
                ? _PinAction(
                    eventId: t.eventId,
                    pinned: pinned.contains(t.eventId),
                    busy: pinning.contains(t.eventId),
                    onPin: () => onPin!(t),
                  )
                : null,
          ),
          for (final row in cards[t.eventId] ?? const <ShoppingProposalRow>[])
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ShoppingProposalCard(
                  row: row,
                  onAccept: () => onAnswer?.call(row.proposal.id, accept: true),
                  onSkip: () => onAnswer?.call(row.proposal.id, accept: false),
                ),
              ),
            ),
          if (t.role == EventRole.agent && actionsOf != null)
            for (final a in mealsLogged(actionsOf!(t.eventId)))
              Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: MealActionCard(action: a),
                ),
              ),
            ],
          ),
        if (current is ChatSending) ...[
          _Bubble(mine: true, text: current.pending, time: null, faded: true),
          _ProgressBubble(label: current.progress ?? 'Agent odpowiada…'),
        ],
      ],
    );
  }

  /// A message with its cards, as one row of the list keys when [keys].
  Widget _row(int index, ConversationEvent t, List<Widget> parts) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: parts,
    );
    if (!keys) return body;
    final agent = t.role == EventRole.agent;
    return KeyRow(
      index: index,
      id: 'turn-${t.eventId}',
      copyText: messageForCopy(t.content, markdown: agent),
      // The bubble shows the cursor, not the row's full width.
      frame: false,
      child: body,
    );
  }

  String _time(DateTime t) {
    final l = t.toLocal();
    final now = DateTime.now();
    final sameDay =
        l.year == now.year && l.month == now.month && l.day == now.day;
    String two(int n) => n.toString().padLeft(2, '0');
    final hm = '${two(l.hour)}:${two(l.minute)}';
    return sameDay ? hm : '${l.year}-${two(l.month)}-${two(l.day)} $hm';
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.mine,
    required this.text,
    required this.time,
    this.faded = false,
    this.pin,
    this.copyKey,
    this.conversationId,
  });

  /// Of the message, whose words may be links (N5).
  final String? conversationId;

  /// The copy button's key, for tests and the a11y tree.
  final Key? copyKey;

  final bool mine;
  final String text;
  final String? time;
  final bool faded;

  /// The pin button under an agent's message (A14 D3).
  final Widget? pin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = mine
        ? theme.colorScheme.primaryContainer
        : theme.colorScheme.surfaceContainerHighest;
    final onColor = mine
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;
    return Opacity(
      opacity: faded ? 0.6 : 1,
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 560),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
          ),
          // The list cursor on this message (A33).
          foregroundDecoration: KeyRow.isCurrent(context)
              ? BoxDecoration(
                  border: Border.all(color: theme.colorScheme.primary, width: 2),
                  borderRadius: BorderRadius.circular(14),
                )
              : null,
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              // The mouse selects the message's text; the agent's renders
              // as markdown (A18 D2).
              SelectionArea(
                child: mine && conversationId != null
                    ? MentionText(
                        text,
                        source: MentionRef(
                          MentionRef.conversation,
                          conversationId!,
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: onColor,
                        ),
                      )
                    : MessageText(text: text, markdown: !mine, color: onColor),
              ),
              if (time != null)
                // The time, then copy (A18 D3) and the agent's pin.
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      time!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: onColor.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(width: 4),
                    CopyMessageButton(
                      key: copyKey,
                      text: text,
                      markdown: !mine,
                      color: onColor.withValues(alpha: 0.7),
                    ),
                    ?pin,
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressBubble extends StatelessWidget {
  const _ProgressBubble({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(label, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.sending,
    required this.onSend,
    required this.onStop,
    this.autofocus = true,
    this.onUpWhenEmpty,
  });

  /// ↑ in the empty field: into the history (A33); false when there is
  /// none yet.
  final bool Function()? onUpWhenEmpty;

  /// The field takes the cursor when the thread opens; not in a box inside a
  /// page, where the page's list keys come first (A28 D7).
  final bool autofocus;

  final TextEditingController controller;
  final FocusNode focus;
  final bool sending;
  final VoidCallback onSend;

  /// Stops the answer in flight (A15 D2); the send button turns into it.
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Semantics(
              container: true,
              // Its own semantics node: without it the field took the whole
              // page as its node, hiding the turns from VoiceOver (A18 D6).
              // First in Tab's order where the page orders it (a matter's
              // page, A28 D7); no effect elsewhere.
              child: FocusTraversalOrder(
                order: const NumericFocusOrder(0),
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, event) {
                    final up = onUpWhenEmpty;
                    final keys = HardwareKeyboard.instance;
                    if (up == null ||
                        event is KeyUpEvent ||
                        event.logicalKey != LogicalKeyboardKey.arrowUp ||
                        controller.text.isNotEmpty ||
                        keys.isShiftPressed ||
                        keys.isAltPressed ||
                        keys.isMetaPressed ||
                        keys.isControlPressed) {
                      return KeyEventResult.ignored;
                    }
                    return up()
                        ? KeyEventResult.handled
                        : KeyEventResult.ignored;
                  },
                  child: Mentionable(
                    controller: controller,
                    child: TextField(
                  key: const Key('conversation-input'),
                  controller: controller,
                  focusNode: focus,
                  autofocus: autofocus,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  // Enter sends without dropping the cursor (A15 D5).
                  onEditingComplete: () {},
                  decoration: const InputDecoration(
                    hintText: 'Napisz wiadomość…  (⌘L, ↑ historia)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (sending)
            IconButton.filledTonal(
              key: const Key('conversation-stop'),
              tooltip: 'Zatrzymaj (Esc)',
              onPressed: onStop,
              icon: const Icon(Icons.stop_rounded),
            )
          else
            IconButton.filled(
              tooltip: 'Wyślij',
              onPressed: onSend,
              icon: const Icon(Icons.send),
            ),
        ],
      ),
    );
  }
}

/// Pins an agent's message: an outlined pin, a spinner while it is pinned, a
/// filled pin once it is (A14 D3).
class _PinAction extends StatelessWidget {
  const _PinAction({
    required this.eventId,
    required this.pinned,
    required this.busy,
    required this.onPin,
  });

  final String eventId;
  final bool pinned;
  final bool busy;
  final VoidCallback onPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (busy) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      key: Key('pin-message-$eventId'),
      tooltip: pinned ? 'Przypięta' : 'Przypnij jako pinezkę',
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      color: pinned ? theme.colorScheme.primary : theme.colorScheme.outline,
      icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
      onPressed: pinned ? null : onPin,
    );
  }
}
