import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';

import 'package:desk_agent/features/matters/matter_words.dart';

MatterEntry _e(MatterEntryKind kind, String text) =>
    MatterEntry(id: 'e', kind: kind, text: text);

void main() {
  test("a link's entry reads in Polish, in the gender of what was linked", () {
    expect(
      storyText(_e(MatterEntryKind.joined, 'routine: Kupić fugę')),
      'Dołączone zadanie: Kupić fugę',
    );
    expect(
      storyText(_e(MatterEntryKind.joined, 'pin: Wymiary')),
      'Dołączona pinezka: Wymiary',
    );
    expect(
      storyText(_e(MatterEntryKind.joined, 'mini matter: Prezent dla mamy')),
      'Dołączona mini sprawa: Prezent dla mamy',
    );
    expect(
      storyText(_e(MatterEntryKind.left, 'mini matter: Kartki')),
      'Odłączona mini sprawa: Kartki',
    );
    expect(
      storyText(_e(MatterEntryKind.left, 'routine: Kupić fugę')),
      'Odłączone zadanie: Kupić fugę',
    );
  });

  test('a closed matter says why it closed, when PA says', () {
    final now = DateTime(2026, 12, 23);
    MatterSummary closed(String? reason) => MatterSummary.fromMap({
      'id': 'm',
      'title': 'T',
      'status': 'closed',
      'closed_reason': ?reason,
    });
    expect(statusLine(closed(null), now), 'Zamknięta');
    expect(statusLine(closed('owner'), now), 'Zamknięta');
    expect(statusLine(closed('parent'), now), 'Zamknięta razem ze sprawą wyżej');
    expect(
      statusLine(closed('last_task'), now),
      'Zamknięta: ostatnie zadanie zrobione',
    );
  });
}
