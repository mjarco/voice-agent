import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/openings_port.dart';

/// An in-memory [OpeningsPort]: [answer] is what each send gets.
class FakeOpenings implements OpeningsPort {
  FakeOpenings({this.rows = const []});

  List<OpenedRow> rows;
  OpeningsSent answer = OpeningsSent.settled;
  final batches = <List<Opening>>[];

  List<String> get sent => [
    for (final b in batches)
      for (final o in b) '${o.kind.name} ${o.ref}',
  ];

  @override
  Future<OpeningsSent> send(List<Opening> openings) async {
    batches.add(openings);
    return answer;
  }

  @override
  Future<List<OpenedRow>> recent() async => rows;
}
