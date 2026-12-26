// DTOs for the personal-agent matters API (ADR-CORE-118 of personal-agent).
//
// A matter is something in the owner's life that runs over days or months
// and has a state. The list row is [MatterSummary]; [MatterDetail] adds the
// timeline (entries and ticks of joined routines, newest first) and the
// links (conversations, routines, pins).
//
// Since personal-agent's ADR-CORE-141 a matter may live inside another one (a
// mini matter): each row carries its parent, the path of matters above it,
// its depth, its mini matters' ids and the progress of its whole tree. An
// older server sends none of it, and every matter reads as a top-level one
// with no progress.
//
// Fields are read tolerantly: a missing or malformed optional one is empty,
// never a TypeError. Only `id` is required.

import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/models/nature.dart';

enum MatterStatus {
  proposed,
  active,
  waiting,
  paused,
  closed,

  /// A status this app does not know yet (a newer server).
  unknown;

  static MatterStatus fromJson(dynamic value) => switch (value) {
        'proposed' => proposed,
        'active' => active,
        'waiting' => waiting,
        'paused' => paused,
        'closed' => closed,
        _ => unknown,
      };

  String toJson() => name;

  /// The status as the owner reads it.
  String get label => switch (this) {
        proposed => 'do przejrzenia',
        active => 'aktywna',
        waiting => 'czeka',
        paused => 'wstrzymana',
        closed => 'zamknięta',
        unknown => 'nieznany',
      };
}

class MatterSummary {
  const MatterSummary({
    required this.id,
    required this.title,
    this.keywords = '',
    this.status = MatterStatus.unknown,
    this.nextStep = '',
    this.waitingFor = '',
    this.fromMatterId,
    this.source = '',
    this.lastEntry = '',
    this.lastActivity,
    this.standingStill = false,
    this.linkCount = 0,
    this.createdAt,
    this.updatedAt,
    this.parentId,
    this.path = const [],
    this.depth = 0,
    this.children = const [],
    this.closedReason,
    this.treeLastActivity,
    this.progress = MatterProgress.none,
    this.hasTree = false,
    this.moved,
    this.nature,
    this.standing = false,
    this.standingAt,
    this.stateLine = '',
    this.stateLineAt,
  });

  final String id;
  final String title;

  /// Free text the owner and the agent find the matter by.
  final String keywords;
  final MatterStatus status;
  final String nextStep;
  final String waitingFor;

  /// The matter this one was split from, if any.
  final String? fromMatterId;

  /// Where the matter was opened: chat, web, phone, review.
  final String source;
  final String lastEntry;
  final DateTime? lastActivity;

  /// Nothing has happened on an open matter for a while (the server decides).
  final bool standingStill;
  final int linkCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  // The tree (ADR-CORE-141 of personal-agent).

  /// The matter this one lives in; null for a top-level matter (or from an
  /// older server).
  final String? parentId;

  /// The matters above, the top-level one first; empty at the top.
  final List<MatterRef> path;
  final int depth;

  /// The ids of its mini matters (direct children).
  final List<String> children;

  /// Why a closed matter closed: `owner`, `last_task`, `parent`; null when
  /// open or not said.
  final String? closedReason;

  /// The last activity anywhere in its tree.
  final DateTime? treeLastActivity;

  /// The commitments of its whole tree.
  final MatterProgress progress;

  /// The server sent the tree's fields (ADR-CORE-141): it takes a parent on
  /// create and moves a matter. False from an older server, where a client
  /// offers neither.
  final bool hasTree;

  /// The last move of its whole tree in the past week; null when nothing
  /// moved.
  final Moved? moved;

  /// What kind of thing it is and how much it matters; null while not known,
  /// or from an older server.
  final Nature? nature;

  /// Pinned on Dziś (personal-agent's ADR-CORE-158): a matter that never
  /// ends, always on the start screen with its line of state. False from an
  /// older server.
  final bool standing;
  final DateTime? standingAt;

  /// The one line of its state Dziś shows, written by its agent or the owner;
  /// "" before any.
  final String stateLine;
  final DateTime? stateLineAt;

  bool get isMini => parentId != null;

  /// The titles from the top-level matter down to this one.
  List<String> get titlePath => [for (final p in path) p.title, title];

  factory MatterSummary.fromMap(Map<String, dynamic> map) => MatterSummary(
        id: map['id'] as String,
        title: _string(map['title']),
        keywords: _string(map['keywords']),
        status: MatterStatus.fromJson(map['status']),
        nextStep: _string(map['next_step']),
        waitingFor: _string(map['waiting_for']),
        fromMatterId: _optString(map['from_matter_id']),
        source: _string(map['source']),
        lastEntry: _string(map['last_entry']),
        lastActivity: _time(map['last_activity']),
        standingStill: map['standing_still'] == true,
        linkCount: map['link_count'] is int ? map['link_count'] as int : 0,
        createdAt: _time(map['created_at']),
        updatedAt: _time(map['updated_at']),
        parentId: _optString(map['parent_id']),
        path: _maps(map['path'])
            .where((p) => _optString(p['id']) != null)
            .map(MatterRef.fromMap)
            .toList(),
        depth: map['depth'] is int ? map['depth'] as int : 0,
        children: map['children'] is List
            ? (map['children'] as List).whereType<String>().toList()
            : const [],
        closedReason: _optString(map['closed_reason']),
        treeLastActivity: _time(map['tree_last_activity']),
        progress: map['progress'] is Map<String, dynamic>
            ? MatterProgress.fromMap(map['progress'] as Map<String, dynamic>)
            : MatterProgress.none,
        hasTree: map['children'] is List || map['progress'] is Map,
        moved: Moved.tryFromMap(map['moved']),
        nature: Nature.tryFromMap(map['nature']),
        standing: map['standing'] == true,
        standingAt: _time(map['standing_at']),
        stateLine: _string(map['state_line']),
        stateLineAt: _time(map['state_line_at']),
      );

  /// Whole days since the last activity (or the last change) up to [now];
  /// null when the server sent neither.
  int? daysStill(DateTime now) {
    final since = lastActivity ?? updatedAt;
    if (since == null) return null;
    final days = now.difference(since).inDays;
    return days < 0 ? 0 : days;
  }
}

/// A matter named by id and title: one above another in its path.
class MatterRef {
  const MatterRef({required this.id, required this.title});

  final String id;
  final String title;

  factory MatterRef.fromMap(Map<String, dynamic> map) =>
      MatterRef(id: map['id'] as String, title: _string(map['title']));
}

/// The commitments of a matter's whole tree (ADR-CORE-141 of personal-agent).
class MatterProgress {
  const MatterProgress({
    this.done = 0,
    this.open = 0,
    this.overdue = 0,
    this.held = 0,
    this.next,
    this.late = Lateness.none,
  });

  /// Nothing counted (an older server, or a matter with no commitments).
  static const none = MatterProgress();

  /// Tasks ticked off as done.
  final int done;

  /// Live commitments (not ended, active or paused).
  final int open;

  /// Active ones past their term.
  final int overdue;

  /// Commitments held because their matter is closed (`matter_closed`).
  final int held;

  /// The first live active task of the tree: overdue, then by day, then
  /// someday ones oldest first; null when there is none.
  final MatterStep? next;

  /// The strongest reading among the passed ones.
  final Lateness late;

  bool get isEmpty => done == 0 && open == 0 && held == 0;

  factory MatterProgress.fromMap(Map<String, dynamic> map) => MatterProgress(
        done: _int(map['done']),
        open: _int(map['open']),
        overdue: _int(map['overdue']),
        held: _int(map['held']),
        late: Lateness.of(overdue: _int(map['overdue']) > 0, tone: map['tone']),
        next: map['next'] is Map<String, dynamic>
            ? MatterStep.tryFromMap(map['next'] as Map<String, dynamic>)
            : null,
      );
}

/// A tree's next step: a live, active task, with the matter it is in.
class MatterStep {
  const MatterStep({
    required this.routineId,
    required this.name,
    required this.matterId,
    this.matterTitle = '',
    this.dueOn,
    this.overdue = false,
  });

  final String routineId;
  final String name;
  final String matterId;
  final String matterTitle;

  /// `YYYY-MM-DD`; null for a someday task.
  final String? dueOn;
  final bool overdue;

  /// Null when the routine or its matter is missing.
  static MatterStep? tryFromMap(Map<String, dynamic> map) {
    final routineId = _optString(map['routine_id']);
    final matterId = _optString(map['matter_id']);
    if (routineId == null || matterId == null) return null;
    return MatterStep(
      routineId: routineId,
      name: _string(map['name']),
      matterId: matterId,
      matterTitle: _string(map['matter_title']),
      dueOn: _optString(map['due_on']),
      overdue: map['overdue'] == true,
    );
  }
}

enum MatterEntryKind {
  opened,
  note,
  status,
  nextStep,
  waitingFor,
  joined,
  left,
  tick,

  /// A joined commitment moved; undone on the commitment.
  progress,
  unknown;

  static MatterEntryKind fromJson(dynamic value) => switch (value) {
        'opened' => opened,
        'note' => note,
        'status' => status,
        'next_step' => nextStep,
        'waiting_for' => waitingFor,
        'joined' => joined,
        'left' => left,
        'tick' => tick,
        'progress' => progress,
        _ => unknown,
      };

  /// What the entry records, as the owner reads it; empty for a note.
  String get label => switch (this) {
        opened => 'otwarta',
        note => '',
        status => 'status',
        nextStep => 'następny krok',
        waitingFor => 'czeka na',
        joined => 'dołączono',
        left => 'odłączono',
        tick => 'odhaczono',
        progress => 'ruszone',
        unknown => '',
      };
}

/// One line of a matter's timeline.
class MatterEntry {
  const MatterEntry({
    this.id,
    required this.kind,
    required this.text,
    this.source,
    this.conversationId,
    this.eventId,
    this.day = '',
    this.createdAt,
  });

  /// Null for a tick of a joined routine: it is undone on the routine, not
  /// removed here.
  final String? id;
  final MatterEntryKind kind;
  final String text;
  final String? source;
  final String? conversationId;
  final String? eventId;

  /// `YYYY-MM-DD` in the owner's zone.
  final String day;
  final DateTime? createdAt;

  bool get removable => id != null;

  factory MatterEntry.fromMap(Map<String, dynamic> map) => MatterEntry(
        id: _optString(map['id']),
        kind: MatterEntryKind.fromJson(map['kind']),
        text: _string(map['text']),
        source: _optString(map['source']),
        conversationId: _optString(map['conversation_id']),
        eventId: _optString(map['event_id']),
        day: _string(map['day']),
        createdAt: _time(map['created_at']),
      );
}

enum MatterLinkKind {
  conversation,
  routine,
  pin,
  unknown;

  static MatterLinkKind fromJson(dynamic value) => switch (value) {
        'conversation' => conversation,
        'routine' => routine,
        'pin' => pin,
        _ => unknown,
      };
}

/// Something joined to a matter: a conversation (or a span of it), a
/// routine, a pin.
class MatterLink {
  const MatterLink({
    required this.id,
    required this.kind,
    required this.targetId,
    this.fromEventId,
    this.toEventId,
    this.label = '',
    this.day,
    this.turns = 0,
    this.missing = false,
    this.createdAt,
    this.lastAt,
    this.summary,
    this.matterId,
    this.matterTitle,
  });

  final String id;
  final MatterLinkKind kind;
  final String targetId;
  final String? fromEventId;
  final String? toEventId;
  final String label;
  final String? day;
  final int turns;

  /// The target is gone (a deleted conversation, routine or pin).
  final bool missing;
  final DateTime? createdAt;

  /// A joined conversation's last turn (personal-agent's ADR-API-126); null
  /// for a routine or a pin, or from an older server.
  final DateTime? lastAt;

  /// The summary personal-agent keeps for a joined conversation's span
  /// (its ADR-CORE-140); null when none was written yet, for a routine or a
  /// pin, or from an older server. Reading a matter never writes one.
  final LinkSummary? summary;

  /// For a link of a matter below this one (`mini_matter_conversations`,
  /// personal-agent's ADR-CORE-141): that matter. Null for the matter's own
  /// links.
  final String? matterId;
  final String? matterTitle;

  factory MatterLink.fromMap(Map<String, dynamic> map) => MatterLink(
        id: map['id'] as String,
        kind: MatterLinkKind.fromJson(map['kind']),
        targetId: _string(map['target_id']),
        fromEventId: _optString(map['from_event_id']),
        toEventId: _optString(map['to_event_id']),
        label: _string(map['label']),
        day: _optString(map['day']),
        turns: map['turns'] is int ? map['turns'] as int : 0,
        missing: map['missing'] == true,
        createdAt: _time(map['created_at']),
        lastAt: _time(map['last_at']),
        summary: LinkSummary.fromJson(map['summary']),
        matterId: _optString(map['matter_id']),
        matterTitle: _optString(map['matter_title']),
      );
}

/// A kept summary of a joined conversation (or of its joined part), as a
/// matter's link carries it.
class LinkSummary {
  const LinkSummary({
    required this.text,
    this.madeAt,
    this.turns = 0,
    this.current = false,
  });

  final String text;
  final DateTime? madeAt;

  /// How many turns it was written from.
  final int turns;

  /// False when the conversation went on since it was written: shown, but a
  /// fresh one should be asked for.
  final bool current;

  /// Null for anything but a map with a non-empty text.
  static LinkSummary? fromJson(dynamic value) {
    if (value is! Map<String, dynamic>) return null;
    final text = _string(value['text']).trim();
    if (text.isEmpty) return null;
    return LinkSummary(
      text: text,
      madeAt: _time(value['made_at']),
      turns: value['turns'] is int ? value['turns'] as int : 0,
      current: value['current'] == true,
    );
  }
}

class MatterDetail {
  const MatterDetail({
    required this.matter,
    this.timeline = const [],
    this.links = const [],
    this.miniMatters = const [],
    this.miniConversations = const [],
  });

  final MatterSummary matter;
  final List<MatterEntry> timeline;
  final List<MatterLink> links;

  /// Its direct mini matters, as list rows (ADR-CORE-141 of personal-agent);
  /// empty from an older server.
  final List<MatterSummary> miniMatters;

  /// The conversations joined to the matters below this one, at any depth,
  /// each with its matter (personal-agent's ADR-CORE-141); empty from an
  /// older server.
  final List<MatterLink> miniConversations;

  String get id => matter.id;

  factory MatterDetail.fromMap(Map<String, dynamic> map) => MatterDetail(
        matter: MatterSummary.fromMap(map),
        timeline: _maps(map['timeline']).map(MatterEntry.fromMap).toList(),
        links: _maps(map['links']).map(MatterLink.fromMap).toList(),
        miniMatters: _maps(map['mini_matters'])
            .where((m) => _optString(m['id']) != null)
            .map(MatterSummary.fromMap)
            .toList(),
        miniConversations: _maps(map['mini_matter_conversations'])
            .map(MatterLink.fromMap)
            .toList(),
      );
}

String _string(dynamic value) => value is String ? value : '';

int _int(dynamic value) => value is int ? value : 0;

String? _optString(dynamic value) =>
    value is String && value.isNotEmpty ? value : null;

DateTime? _time(dynamic value) =>
    value is String ? DateTime.tryParse(value) : null;

Iterable<Map<String, dynamic>> _maps(dynamic value) =>
    value is List ? value.whereType<Map<String, dynamic>>() : const [];
