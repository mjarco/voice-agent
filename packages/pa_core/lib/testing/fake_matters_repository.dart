import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';

/// An in-memory [MattersRepository] for the matters tests of both apps: it
/// records each call as a line in [calls] and throws [error] from the next
/// write when set.
class FakeMattersRepository implements MattersRepository {
  FakeMattersRepository({
    List<MatterSummary>? matters,
    Map<String, MatterDetail>? details,
  }) : matters = matters ?? [],
       details = details ?? {};

  List<MatterSummary> matters;
  Map<String, MatterDetail> details;
  final calls = <String>[];
  Object? fetchError;
  Object? error;
  int fetches = 0;

  void _check(String call) {
    calls.add(call);
    final e = error;
    if (e != null) {
      error = null;
      throw e;
    }
  }

  @override
  Future<List<MatterSummary>> fetchMatters({
    MatterFilter filter = MatterFilter.current,
  }) async {
    fetches++;
    if (fetchError != null) throw fetchError!;
    return switch (filter) {
      MatterFilter.proposed =>
        matters.where((m) => m.status == MatterStatus.proposed).toList(),
      _ => matters.where((m) => m.status != MatterStatus.proposed).toList(),
    };
  }

  @override
  Future<MatterDetail> fetchMatter(String id) async {
    fetches++;
    if (fetchError != null) throw fetchError!;
    final d = details[id];
    if (d == null) throw MatterNotFoundException();
    return d;
  }

  @override
  Future<MatterDetail> createMatter({
    required String title,
    String keywords = '',
    String nextStep = '',
    String? parentId,
  }) async {
    _check(
      'create $title|$keywords|$nextStep'
      '${parentId == null ? '' : ' in $parentId'}',
    );
    final m = MatterSummary(
      id: 'new',
      title: title,
      keywords: keywords,
      nextStep: nextStep,
      status: MatterStatus.active,
      parentId: parentId,
    );
    matters = [...matters, m];
    return details['new'] = MatterDetail(matter: m);
  }

  @override
  Future<MatterDetail> moveMatter(String id, {String? parentId}) async {
    _check('move $id to ${parentId ?? 'top'}');
    final old = details[id];
    final m = old?.matter ?? matters.firstWhere((m) => m.id == id);
    final moved = MatterSummary(
      id: id,
      title: m.title,
      keywords: m.keywords,
      status: m.status,
      nextStep: m.nextStep,
      waitingFor: m.waitingFor,
      parentId: parentId,
      children: m.children,
      progress: m.progress,
      hasTree: m.hasTree,
    );
    matters = [for (final x in matters) x.id == id ? moved : x];
    return details[id] = MatterDetail(
      matter: moved,
      timeline: old?.timeline ?? const [],
      links: old?.links ?? const [],
      miniMatters: old?.miniMatters ?? const [],
      miniConversations: old?.miniConversations ?? const [],
    );
  }

  @override
  Future<MatterDetail> editMatter(
    String id, {
    String? title,
    String? keywords,
    MatterStatus? status,
    String? nextStep,
    String? waitingFor,
    bool? standing,
    String? stateLine,
  }) async {
    _check(
      'edit $id title=$title keywords=$keywords status=${status?.name} '
      'next=$nextStep waiting=$waitingFor'
      '${standing == null ? '' : ' standing=$standing'}'
      '${stateLine == null ? '' : ' line=$stateLine'}',
    );
    final old = details[id]!;
    final m = old.matter;
    return details[id] = MatterDetail(
      matter: MatterSummary(
        id: id,
        title: title ?? m.title,
        keywords: keywords ?? m.keywords,
        status: status ?? m.status,
        nextStep: nextStep ?? m.nextStep,
        waitingFor: waitingFor ?? m.waitingFor,
        standing: standing ?? m.standing,
        standingAt: (standing ?? m.standing)
            ? (m.standingAt ?? DateTime(2026, 12, 26, 12))
            : null,
        stateLine: stateLine ?? m.stateLine,
        stateLineAt: stateLine != null ? DateTime(2026, 12, 26, 12) : m.stateLineAt,
        parentId: m.parentId,
        path: m.path,
        depth: m.depth,
        children: m.children,
        progress: m.progress,
        hasTree: m.hasTree,
      ),
      timeline: old.timeline,
      links: old.links,
      miniMatters: old.miniMatters,
      miniConversations: old.miniConversations,
    );
  }

  @override
  Future<void> deleteMatter(String id) async {
    _check('delete $id');
    details.remove(id);
    matters = matters.where((m) => m.id != id).toList();
  }

  @override
  Future<MatterDetail> accept(String id, MatterStatus status) async {
    _check('accept $id ${status.name}');
    matters = [
      for (final m in matters)
        m.id == id ? MatterSummary(id: id, title: m.title, status: status) : m,
    ];
    final old = details[id];
    return details[id] = MatterDetail(
      matter: MatterSummary(
        id: id,
        title: old?.matter.title ?? id,
        status: status,
      ),
      timeline: old?.timeline ?? const [],
      links: old?.links ?? const [],
    );
  }

  @override
  Future<void> drop(String id) async {
    _check('drop $id');
    details.remove(id);
    matters = matters.where((m) => m.id != id).toList();
  }

  @override
  Future<MatterEntry> addEntry(String id, String text) async {
    _check('entry $id $text');
    final entry = MatterEntry(
      id: 'e-new',
      kind: MatterEntryKind.note,
      text: text,
    );
    final old = details[id]!;
    details[id] = MatterDetail(
      matter: old.matter,
      timeline: [entry, ...old.timeline],
      links: old.links,
      miniMatters: old.miniMatters,
      miniConversations: old.miniConversations,
    );
    return entry;
  }

  @override
  Future<void> deleteEntry(String id, String entryId) async {
    _check('delete-entry $id $entryId');
    final old = details[id]!;
    details[id] = MatterDetail(
      matter: old.matter,
      timeline: old.timeline.where((e) => e.id != entryId).toList(),
      links: old.links,
      miniMatters: old.miniMatters,
      miniConversations: old.miniConversations,
    );
  }

  @override
  Future<void> unlink(String id, String linkId) async {
    _check('unlink $id $linkId');
    final old = details[id]!;
    details[id] = MatterDetail(
      matter: old.matter,
      timeline: old.timeline,
      links: old.links.where((l) => l.id != linkId).toList(),
      miniMatters: old.miniMatters,
      miniConversations: old.miniConversations,
    );
  }

  @override
  Future<MatterLink> link(
    String id,
    MatterLinkKind kind,
    String targetId,
  ) async {
    _check('link $id ${kind.name} $targetId');
    final link = MatterLink(
      id: 'l-$targetId',
      kind: kind,
      targetId: targetId,
      label: targetId,
    );
    final old = details[id]!;
    details[id] = MatterDetail(
      matter: old.matter,
      timeline: old.timeline,
      links: [...old.links, link],
      miniMatters: old.miniMatters,
      miniConversations: old.miniConversations,
    );
    return link;
  }

  /// The agenda per matter id; a task's tick or archive moves it out.
  Map<String, List<Routine>> tasks = {};
  Object? tasksError;
  int taskFetches = 0;

  @override
  Future<List<Routine>> fetchTasks(String matterId) async {
    taskFetches++;
    if (tasksError != null) throw tasksError!;
    return tasks[matterId] ?? const [];
  }

  @override
  Future<Routine> addTask(String matterId, String name, {String? dueOn}) async {
    _check('add-task $matterId $name ${dueOn ?? 'someday'}');
    final r = Routine(
      id: 'r-new',
      name: name,
      kind: dueOn == null ? RoutineKind.someday : RoutineKind.oneOff,
      dueOn: dueOn,
      nextDue: dueOn,
      status: RoutineStatus.active,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    tasks[matterId] = [...?tasks[matterId], r];
    return r;
  }

  @override
  Future<void> resolveTask(String routineId, {String? scheduledFor}) async =>
      _check('resolve $routineId ${scheduledFor ?? '-'}');

  @override
  Future<void> unresolveTask(String routineId, {String? scheduledFor}) async =>
      _check('unresolve $routineId ${scheduledFor ?? '-'}');

  @override
  Future<void> archiveTask(String routineId) async =>
      _check('archive $routineId');
}
