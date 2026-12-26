import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/models/today.dart';

void main() {
  const map = {
    'kind': 'deadline',
    'kind_label': 'Termin',
    'kind_by': 'agent',
    'importance': 'high',
    'importance_label': 'Ważne',
    'importance_by': 'owner',
    'fields': [
      {'key': 'demanded_by', 'label': 'Kto wymaga?', 'value': 'urząd'},
      {'label': 'bez klucza'},
      7,
    ],
    'needs_date': true,
  };

  test('a nature is read whole, tells a guess, and survives a copy', () {
    final n = Nature.tryFromMap(map)!;
    expect(n.kindGuessed, isTrue);
    expect(n.importanceGuessed, isFalse);
    expect(n.fields.single.value, 'urząd');
    expect(Nature.tryFromMap(n.toMap())!.toMap(), n.toMap());
  });

  test('nothing known, or nonsense, is no nature', () {
    expect(Nature.tryFromMap(null), isNull);
    expect(Nature.tryFromMap('x'), isNull);
    expect(Nature.tryFromMap(const {'kind': 3, 'fields': 'x'}), isNull);
  });

  test('a passed date reads by its tone; without one as before kinds', () {
    Lateness of(bool overdue, [String? tone]) =>
        Lateness.of(overdue: overdue, tone: tone);
    expect(of(false, 'red'), Lateness.none);
    expect(of(true, 'none'), Lateness.none);
    expect(of(true, 'orange'), Lateness.orange);
    expect(of(true, 'red'), Lateness.red);
    expect(of(true), Lateness.plain);
    Lateness byKind(String kind) =>
        Lateness.ofNature(overdue: true, nature: Nature(kind: kind));
    expect(byKind('idea'), Lateness.none);
    expect(byKind('deadline'), Lateness.red);
    expect(byKind('errand'), Lateness.orange);
    expect(byKind(''), Lateness.orange);
    expect(Lateness.ofNature(overdue: true), Lateness.plain);
  });

  test('an agenda row keeps kind, tone and triage in the copy on the device', () {
    final row = AgendaRoutineItem.fromMap(const {
      'routine_id': 'r1',
      'routine_name': 'Wniosek',
      'scheduled_for': '2026-12-20',
      'status': 'pending',
      'overdue': true,
      'tone': 'red',
      'nature': map,
      'triage': true,
    });
    final again = AgendaRoutineItem.fromMap(row.toMap());
    expect(again.late, Lateness.red);
    expect(again.nature!.kind, 'deadline');
    expect(again.isTriage, isTrue);
  });

  test('a day\'s row and a matter\'s count carry the tone', () {
    final item = TodayItem.fromMap(const {
      'title': 'x',
      'overdue': true,
      'tone': 'orange',
      'nature': map,
    });
    expect(item.late, Lateness.orange);
    expect(item.nature!.isHigh, isTrue);
    final m = MatterSummary.fromMap(const {
      'id': 'm1',
      'title': 'x',
      'status': 'active',
      'nature': map,
      'progress': {'done': 1, 'overdue': 2, 'tone': 'none'},
    });
    expect(m.nature!.kind, 'deadline');
    expect(m.progress.late, Lateness.none);
  });

  test('an opened row says when and where, and what is gone', () {
    OpenedRow row(Map<String, dynamic> more) => OpenedRow.tryFromMap({
      'kind': 'matter',
      'id': 'm1',
      'title': 'x',
      'client': 'phone',
      'at': DateTime(2026, 12, 25, 9, 5).toUtc().toIso8601String(),
      ...more,
    })!;
    final now = DateTime(2026, 12, 26, 1);
    expect(row({}).line(now), 'wczoraj 09:05 · telefon');
    expect(row({'status': 'closed'}).line(now), endsWith('zakończone'));
    expect(row({'gone': true}).line(now), endsWith('usunięte'));
    expect(OpenedRow.tryFromMap(const {'kind': 'pin', 'id': 'p'}), isNull);
    expect(OpenedRow.tryFromMap(const {'kind': 'file'}), isNull);
  });
}
