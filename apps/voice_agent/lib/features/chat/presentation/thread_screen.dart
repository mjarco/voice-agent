import 'dart:async';

import 'package:flutter/material.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/core/theme/app_colors.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/agent_action.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:voice_agent/core/widgets/triage_actions.dart';
import 'package:voice_agent/core/widgets/agent_markdown_style.dart';
import 'package:voice_agent/core/widgets/shopping_proposal_card.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/chat/domain/chat_state.dart';
import 'package:voice_agent/features/chat/presentation/chat_providers.dart';
import 'package:voice_agent/core/widgets/mention_text.dart';
import 'package:pa_core/core/models/mention.dart';

class ThreadScreen extends ConsumerStatefulWidget {
  const ThreadScreen({
    super.key,
    required this.conversationId,
    this.subject = UtteranceSubject.day,
    this.actionCard,
    this.initialText,
  });

  final String conversationId;

  /// A text typed in the conversation field: sent once, as soon as the
  /// thread is loaded, through the thread's own send.
  final String? initialText;

  /// The subject a new thread is opened in (Napisz on a matter's screen,
  /// `/conversation/new?matter=<id>`, or the diet's, `?subject=diet`); its
  /// turns carry it (ADR-NET-008, ADR-NET-009).
  final UtteranceSubject subject;

  /// The card of one thing a reply did, under the reply (ADR-NET-009); the
  /// app hands it in, as to the conversation field. Null: no cards.
  final Widget Function(AgentAction action)? actionCard;

  @override
  ConsumerState<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends ConsumerState<ThreadScreen> {
  final _textController = TextEditingController();

  /// The thread's provider key: a new thread in a subject is its own.
  String get _key => widget.conversationId == 'new' && !widget.subject.isDay
      ? newThreadIn(widget.subject)
      : widget.conversationId;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Napisz opens a new thread each time, not the last one written there;
    // so does a text typed with no conversation to go to.
    if (_key != widget.conversationId ||
        (widget.conversationId == 'new' && widget.initialText != null)) {
      ref.invalidate(threadNotifierProvider(_key));
    }
    ref.read(threadNotifierProvider(_key).notifier).refreshProposals();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  /// Pin flow for an agent message (proposal 046): suggest a name, confirm
  /// in a dialog, then create. The notifier owns the network calls and the
  /// in-flight / pinned sets; this method only drives the dialog and SnackBars.
  Future<void> _startPin(ConversationEvent event) async {
    final notifier =
        ref.read(threadNotifierProvider(_key).notifier);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);

    final PinSuggestion? suggestion;
    try {
      suggestion = await notifier.beginPin(event.conversationId, event.eventId);
    } catch (e) {
      // Not only Exception: a malformed answer throws a TypeError, which must
      // not pass silently.
      messenger.showSnackBar(
        SnackBar(content: Text('Could not prepare pin: $e')),
      );
      return;
    }
    // Already pinned or a flow is already running for this message.
    if (suggestion == null) return;
    if (!mounted) return;
    final picked = suggestion;

    final confirmed = await showDialog<_PinConfirmation>(
      context: context,
      builder: (_) => _PinConfirmDialog(suggestion: picked),
    );
    if (confirmed == null) {
      notifier.cancelPin(event.eventId);
      return;
    }

    try {
      final created = await notifier.confirmPin(
        event.conversationId,
        event.eventId,
        name: confirmed.name,
      );
      if (!mounted) return;
      // The newest answer shows at once, not behind an older one.
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Pinned as "${created.pin.pinName}"'),
          // A snackbar with an action stays until dismissed unless told
          // otherwise; "Open" is an offer, not a question.
          persist: false,
          action: SnackBarAction(
            label: 'Open',
            // The snackbar outlives this thread's page; its router does not.
            onPressed: () => router.push('/pins'),
          ),
        ),
      );
    } catch (e) {
      // A TypeError from a malformed answer still gets its SnackBar.
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text('Could not pin: $e')));
    }
  }

  /// Whether [ThreadScreen.initialText] went out.
  bool _initialSent = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(threadNotifierProvider(_key));
    return OpeningWatch(
      kind: OpenedKind.conversation,
      // A new one counts once PA has given it an id.
      id: widget.conversationId != 'new'
          ? widget.conversationId
          : switch (state) {
              ThreadLoaded(:final conversation) => conversation.conversationId,
              _ => null,
            },
      child: _thread(context, state),
    );
  }

  Widget _thread(BuildContext context, ThreadState state) {
    final notifier =
        ref.read(threadNotifierProvider(_key).notifier);
    // A turn of a matter's thread may close its triage (triage_step,
    // triage_postpone): when the reply ends, the agenda and the triages are
    // read again, so the bar and the marks follow.
    ref.listen(threadNotifierProvider(_key), (prev, next) {
      final ended = prev is ThreadStreaming && next is! ThreadStreaming;
      if (ended &&
          (widget.subject.matterId != null ||
              prev.conversation?.matterId != null)) {
        ref.read(agendaChangesProvider.notifier).state++;
      }
    });
    final initial = widget.initialText;
    if (!_initialSent &&
        initial != null &&
        (state is ThreadLoaded || state is ThreadEmpty)) {
      _initialSent = true;
      final closed = state is ThreadLoaded &&
          state.conversation.status == ConversationStatus.closed;
      if (closed) {
        // A closed thread takes no turn: the text waits in its composer
        // rather than vanish.
        _textController.text = initial;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(notifier.send(initial));
        });
      }
    }

    final String title;
    final Conversation? conversation;
    final List<ConversationEvent> events;
    final List<ShoppingProposalRow> proposals;
    final List<ModelInfo> models;
    final List<BackendInfo> backends;
    final String? selectedModel;
    final String? selectedBackend;
    final bool isStreaming;
    final String? pendingMessage;
    final String? toolProgress;
    final bool isClosed;

    switch (state) {
      case ThreadLoading():
        return Scaffold(
          appBar: AppBar(title: const Text('Loading\u2026')),
          body: const Center(child: CircularProgressIndicator()),
        );

      case ThreadError(message: final msg, previousState: final prev):
        return Scaffold(
          appBar: AppBar(title: const Text('Error')),
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(msg),
                const SizedBox(height: 16),
                if (prev != null)
                  ElevatedButton(
                    key: const Key('thread-retry-button'),
                    onPressed: notifier.load,
                    child: const Text('Retry'),
                  ),
              ],
            ),
          ),
        );

      case ThreadEmpty(
          models: final m,
          backends: final b,
          selectedModel: final sm,
          selectedBackend: final sb,
        ):
        title = 'New Chat';
        conversation = null;
        events = const [];
        proposals = const [];
        models = m;
        backends = b;
        selectedModel = sm;
        selectedBackend = sb;
        isStreaming = false;
        pendingMessage = null;
        toolProgress = null;
        isClosed = false;

      case ThreadLoaded(
          conversation: final conv,
          events: final e,
          proposals: final p,
          models: final m,
          backends: final b,
          selectedModel: final sm,
          selectedBackend: final sb,
        ):
        title = conv.firstMessagePreview ?? 'New Chat';
        conversation = conv;
        events = e;
        proposals = p;
        models = m;
        backends = b;
        selectedModel = sm;
        selectedBackend = sb;
        isStreaming = false;
        pendingMessage = null;
        toolProgress = null;
        isClosed = conv.status == ConversationStatus.closed;

      case ThreadStreaming(
          conversation: final conv,
          events: final e,
          proposals: final p,
          models: final m,
          backends: final b,
          selectedModel: final sm,
          selectedBackend: final sb,
          pendingUserMessage: final pm,
          toolProgress: final tp,
        ):
        title = conv?.firstMessagePreview ?? 'New Chat';
        conversation = conv;
        events = e;
        proposals = p;
        models = m;
        backends = b;
        selectedModel = sm;
        selectedBackend = sb;
        isStreaming = true;
        pendingMessage = pm;
        toolProgress = tp;
        isClosed = false;
    }

    // The matter the conversation belongs to opens from its header (04 §5).
    final matterId = conversation?.matterId;
    final Widget? matterLine = matterId != null
        ? ListTile(
            key: const Key('thread-matter'),
            dense: true,
            leading: const Icon(Icons.folder_outlined),
            title: Text('Sprawa: ${conversation?.matterTitle ?? ''}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/matter/$matterId'),
          )
        : widget.subject.matterId != null
            ? const ListTile(
                key: Key('thread-matter-new'),
                dense: true,
                leading: Icon(Icons.folder_outlined),
                title: Text('Nowa rozmowa w tej sprawie'),
              )
            : widget.subject.isDiet || conversation?.subject == 'diet'
                ? const ListTile(
                    key: Key('thread-diet'),
                    dense: true,
                    leading: Icon(Icons.restaurant_outlined),
                    title: Text('Jedzenie'),
                  )
                : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        bottom: matterLine == null
            ? null
            : PreferredSize(preferredSize: const Size.fromHeight(48), child: matterLine),
        actions: [
          _ModelBackendPicker(
            models: models,
            backends: backends,
            selectedModel: selectedModel,
            selectedBackend: selectedBackend,
            onSelectModel: notifier.selectModel,
            onSelectBackend: notifier.selectBackend,
          ),
          IconButton(
            key: const Key('thread-settings-icon'),
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: Column(
        children: [
          // An open triage of this matter: "Przełóż" stays at hand during its
          // talk (A2 of the triage, ADR-CORE-138 of personal-agent).
          if ((matterId ?? widget.subject.matterId) != null)
            TriageBar(
              matterId: (matterId ?? widget.subject.matterId)!,
              talk: false,
            ),
          Expanded(
            child: ListView(
              key: const Key('thread-message-list'),
              reverse: true,
              children: [
                if (isStreaming) _TypingIndicator(toolProgress: toolProgress),
                if (pendingMessage != null)
                  _MessageBubble(
                    key: const Key('thread-pending-message'),
                    content: pendingMessage,
                    role: EventRole.user,
                    pending: true,
                  ),
                ...(() {
                  final reversed = events.reversed.toList();
                  final cards = _proposalsByAnchor(events, proposals);
                  final widgets = <Widget>[];
                  for (var i = 0; i < reversed.length; i++) {
                    final event = reversed[i];
                    // The list is reversed: what goes first shows lowest, so a
                    // card comes before its anchor and the newest card first.
                    for (final row
                        in (cards[event.eventId] ?? const []).reversed) {
                      widgets.add(ShoppingProposalCard(
                        key: Key('shopping-proposal-${row.proposal.id}'),
                        row: row,
                        onAccept: () => notifier.answerProposal(
                          row.proposal.id,
                          accept: true,
                        ),
                        onSkip: () => notifier.answerProposal(
                          row.proposal.id,
                          accept: false,
                        ),
                      ));
                    }
                    // What the reply did stands under it (ADR-NET-009).
                    if (widget.actionCard != null && event.role == EventRole.agent) {
                      for (final a in notifier.actionsOf(event.eventId).reversed) {
                        widgets.add(widget.actionCard!(a));
                      }
                    }
                    final canPin = event.role == EventRole.agent &&
                        event.conversationId.isNotEmpty;
                    widgets.add(_MessageBubble(
                      key: Key('thread-event-${event.eventId}'),
                      content: event.content,
                      role: event.role,
                      eventId: event.eventId,
                      canPin: canPin,
                      conversationId: event.conversationId,
                      pinned: canPin && notifier.isPinned(event.eventId),
                      pinInFlight:
                          canPin && notifier.isPinInFlight(event.eventId),
                      onPin: canPin ? () => _startPin(event) : null,
                    ));
                  }
                  return widgets;
                })(),
              ],
            ),
          ),
          if (isClosed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                'Conversation closed',
                key: const Key('thread-closed-label'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
              ),
            ),
          _InputBar(
            controller: _textController,
            canSend: !isStreaming && !isClosed,
            isStreaming: isStreaming,
            onSend: (text) {
              notifier.send(text);
              _textController.clear();
            },
            onCancel: notifier.cancelStream,
          ),
        ],
      ),
    );
  }
}

/// The event each card sits under: the reply to the message that proposed it,
/// or the message itself when no reply followed. A proposal whose message is not
/// in the thread is not shown.
Map<String, List<ShoppingProposalRow>> _proposalsByAnchor(
  List<ConversationEvent> events,
  List<ShoppingProposalRow> rows,
) {
  final indexById = {
    for (var i = 0; i < events.length; i++) events[i].eventId: i,
  };
  final anchors = <String, List<ShoppingProposalRow>>{};
  for (final row in rows) {
    final index = indexById[row.proposal.userEventId];
    if (index == null) continue;
    final next = index + 1 < events.length ? events[index + 1] : null;
    final anchor = next?.role == EventRole.agent ? next! : events[index];
    anchors.putIfAbsent(anchor.eventId, () => []).add(row);
  }
  return anchors;
}

final _ssmlLangStrip =
    RegExp(r'<lang xml:lang="[a-z]{2,3}(?:-[A-Z]{2,4})?">|</lang>');

String _stripSsmlLang(String text) => text.replaceAll(_ssmlLangStrip, '');

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    super.key,
    required this.content,
    required this.role,
    this.pending = false,
    this.eventId,
    this.conversationId = '',
    this.canPin = false,
    this.pinned = false,
    this.pinInFlight = false,
    this.onPin,
  });

  final String content;
  final EventRole role;
  final bool pending;

  /// Backend event id — present only for persisted messages (proposal 046).
  final String? eventId;

  /// Whose links stand in the owner's words; empty while it has no id.
  final String conversationId;

  /// Whether the pin affordance is shown. True only for agent messages that
  /// have a real server identity (an [eventId] + conversation id).
  final bool canPin;
  final bool pinned;
  final bool pinInFlight;
  final VoidCallback? onPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isUser = role == EventRole.user;

    // The owner's in solid teal, the agent's as glass (off-roadmap S4).
    final colors = AppColors.of(context);
    final bubbleColor = isUser
        ? cs.primary.withAlpha(pending ? 128 : 255)
        : Color.alphaBlend(colors.glassFill, colors.background.withValues(alpha: 0.22));
    final fgColor = isUser ? cs.onPrimary : cs.onSurface;

    final Widget body;
    if (isUser) {
      body = MentionText(
        content,
        key: Key('bubble-$role'),
        source: MentionRef(MentionRef.conversation, conversationId),
        selectable: true,
        style: TextStyle(color: fgColor, height: 1.4),
        // On the accent's own colour a link is told by the line under it.
        linkStyle: TextStyle(
          decoration: TextDecoration.underline,
          decorationColor: fgColor,
        ),
      );
    } else {
      body = MarkdownBody(
        key: Key('bubble-$role'),
        data: _stripSsmlLang(content),
        selectable: true,
        styleSheet: agentMarkdownStyle(theme),
        softLineBreak: true,
      );
    }

    final Widget bubbleContent;
    if (canPin) {
      bubbleContent = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          body,
          Align(
            alignment: Alignment.centerRight,
            child: _PinButton(
              eventId: eventId,
              pinned: pinned,
              inFlight: pinInFlight,
              onPin: onPin,
            ),
          ),
        ],
      );
    } else {
      bubbleContent = body;
    }

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: isUser ? 10 : 12,
        ),
        constraints: BoxConstraints(
          maxWidth:
              MediaQuery.of(context).size.width * (isUser ? 0.78 : 0.92),
        ),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(22),
            topRight: const Radius.circular(22),
            bottomLeft: Radius.circular(isUser ? 22 : 6),
            bottomRight: Radius.circular(isUser ? 6 : 22),
          ),
          border: isUser ? null : Border.all(color: colors.glassLine),
        ),
        child: bubbleContent,
      ),
    );
  }
}

/// Pin affordance on an agent bubble: a spinner while a pin flow runs, a filled
/// pin once saved, an outlined pin otherwise (proposal 046).
class _PinButton extends StatelessWidget {
  const _PinButton({
    required this.eventId,
    required this.pinned,
    required this.inFlight,
    required this.onPin,
  });

  final String? eventId;
  final bool pinned;
  final bool inFlight;
  final VoidCallback? onPin;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (inFlight) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      key: eventId != null ? Key('pin-button-$eventId') : null,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      tooltip: pinned ? 'Pinned' : 'Pin this message',
      color: pinned ? cs.primary : cs.onSurfaceVariant,
      icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
      onPressed: pinned ? null : onPin,
    );
  }
}

/// User's confirmed pin name from [_PinConfirmDialog].
class _PinConfirmation {
  const _PinConfirmation({required this.name});
  final String name;
}

/// Confirm dialog seeded from the backend suggestion. Edits the name only;
/// the pin body is the verbatim message, copied server-side (proposal 046).
class _PinConfirmDialog extends StatefulWidget {
  const _PinConfirmDialog({required this.suggestion});

  final PinSuggestion suggestion;

  @override
  State<_PinConfirmDialog> createState() => _PinConfirmDialogState();
}

class _PinConfirmDialogState extends State<_PinConfirmDialog> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.suggestion.name);

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(_PinConfirmation(name: name));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('pin-confirm-dialog'),
      title: const Text('Pin this message'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('pin-name-field'),
            controller: _nameController,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Name',
              hintText: 'What to call this reference',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('pin-cancel-button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('pin-confirm-button'),
          onPressed:
              _nameController.text.trim().isEmpty ? null : _submit,
          child: const Text('Pin'),
        ),
      ],
    );
  }
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator({this.toolProgress});

  final String? toolProgress;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: const Key('thread-typing-indicator'),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.of(context).chip,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.of(context).glassLine),
        ),
        child: Text(
          toolProgress ?? 'Thinking\u2026',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _ModelBackendPicker extends StatelessWidget {
  const _ModelBackendPicker({
    required this.models,
    required this.backends,
    required this.selectedModel,
    required this.selectedBackend,
    required this.onSelectModel,
    required this.onSelectBackend,
  });

  final List<ModelInfo> models;
  final List<BackendInfo> backends;
  final String? selectedModel;
  final String? selectedBackend;
  final void Function(String?) onSelectModel;
  final void Function(String?) onSelectBackend;

  @override
  Widget build(BuildContext context) {
    if (backends.isEmpty) return const SizedBox.shrink();
    final currentBackend = backends.firstWhere(
      (b) => b.id == selectedBackend,
      orElse: () => backends.first,
    );
    return TextButton(
      key: const Key('thread-model-picker'),
      onPressed: () => _showPicker(context),
      child: Text(currentBackend.name),
    );
  }

  void _showPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => _ModelPickerSheet(
        models: models,
        backends: backends,
        selectedModel: selectedModel,
        selectedBackend: selectedBackend,
        onSelectModel: onSelectModel,
        onSelectBackend: onSelectBackend,
      ),
    );
  }
}

class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet({
    required this.models,
    required this.backends,
    required this.selectedModel,
    required this.selectedBackend,
    required this.onSelectModel,
    required this.onSelectBackend,
  });

  final List<ModelInfo> models;
  final List<BackendInfo> backends;
  final String? selectedModel;
  final String? selectedBackend;
  final void Function(String?) onSelectModel;
  final void Function(String?) onSelectBackend;

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet> {
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Backend',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            RadioGroup<String>(
              groupValue: widget.selectedBackend,
              onChanged: (v) {
                if (v == null) return;
                final backend =
                    widget.backends.firstWhere((b) => b.id == v);
                if (!backend.available) return;
                widget.onSelectBackend(v);
                Navigator.of(context).pop();
              },
              child: Column(
                children: widget.backends
                    .map(
                      (b) => ListTile(
                        key: Key('backend-option-${b.id}'),
                        enabled: b.available,
                        title: Text(b.name),
                        subtitle:
                            b.available ? null : const Text('Unavailable'),
                        leading: Radio<String>(value: b.id),
                      ),
                    )
                    .toList(),
              ),
            ),
            if (widget.models.isNotEmpty) ...[
              const Divider(),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  'Model',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButton<String>(
                  key: const Key('model-dropdown'),
                  isExpanded: true,
                  value: widget.selectedModel,
                  hint: const Text('Default model'),
                  items: widget.models
                      .map(
                        (m) => DropdownMenuItem(
                          value: m.id,
                          child: Text(m.name),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    widget.onSelectModel(v);
                    Navigator.of(context).pop();
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.canSend,
    required this.isStreaming,
    required this.onSend,
    required this.onCancel,
  });

  final TextEditingController controller;
  final bool canSend;
  final bool isStreaming;
  final void Function(String text) onSend;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    // A glass pill, as the conversation field (off-roadmap S4).
    return SafeArea(
      child: GlassSurface(
        blur: true,
        radius: 28,
        margin: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('thread-input-field'),
                controller: controller,
                enabled: canSend,
                maxLines: null,
                decoration: const InputDecoration(
                  hintText: 'Message\u2026',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onSubmitted: canSend ? (t) => onSend(t.trim()) : null,
              ),
            ),
            const SizedBox(width: 8),
            if (isStreaming)
              IconButton(
                key: const Key('thread-cancel-button'),
                icon: const Icon(Icons.stop_circle_outlined),
                tooltip: 'Stop',
                onPressed: onCancel,
              )
            else
              IconButton(
                key: const Key('thread-send-button'),
                icon: const Icon(Icons.send),
                tooltip: 'Send',
                onPressed: canSend
                    ? () {
                        final text = controller.text.trim();
                        if (text.isEmpty) return;
                        onSend(text);
                      }
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}
