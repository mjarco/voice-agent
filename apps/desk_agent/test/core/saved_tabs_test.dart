import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/tabs/saved_tabs.dart';

/// The tabs as kept over a restart (Z2 D9).
void main() {
  test('tabs, the one shown and the closed ones round-trip', () {
    const saved = SavedTabs(
      tabs: [
        ViewSeed(),
        ViewSeed(
          section: DeskSection.sprawy,
          pages: [
            MatterPageRequest('m1', taskId: 't1'),
            FilePageRequest('a/b.md'),
          ],
          back: [DeskSection.dzis, DeskSection.agenda],
          forward: [
            ForwardPage(SettingsPageRequest()),
            ForwardSection(DeskSection.pliki),
          ],
        ),
      ],
      active: 1,
      closed: [
        ViewSeed(section: DeskSection.agenda, pages: [RoutinesPageRequest()]),
      ],
    );
    final back = SavedTabs.decode(saved.encode())!;
    expect(back.active, 1);
    expect(back.tabs, hasLength(2));
    final t = back.tabs[1];
    expect(t.section, DeskSection.sprawy);
    expect(t.pages.first, isA<MatterPageRequest>());
    expect((t.pages.first as MatterPageRequest).taskId, 't1');
    expect((t.pages.last as FilePageRequest).path, 'a/b.md');
    expect(t.back, [DeskSection.dzis, DeskSection.agenda]);
    expect((t.forward.first as ForwardPage).page, isA<SettingsPageRequest>());
    expect((t.forward.last as ForwardSection).section, DeskSection.pliki);
    expect(back.closed.single.section, DeskSection.agenda);
    expect(back.closed.single.pages.single, isA<RoutinesPageRequest>());
    expect(back.encode(), saved.encode());
  });

  test('what this version cannot read is dropped; damaged is nothing', () {
    final back = SavedTabs.decode(
      '{"tabs":[{"section":"sprawy","pages":[{"kind":"hologram"},'
      '{"kind":"settings"}],"back":["agenda","x"],'
      '"forward":[{"page":{"kind":"x"}},{"section":"zakupy"}]},'
      '{"section":"hologram","pages":[{"kind":"settings"}],'
      '"forward":[{"section":"zakupy"}]}],"active":7}',
    )!;
    final t = back.tabs.first;
    expect(t.section, DeskSection.sprawy);
    expect(t.pages.single, isA<SettingsPageRequest>());
    expect(t.back, [DeskSection.agenda]);
    expect((t.forward.single as ForwardSection).section, DeskSection.zakupy);
    // A section it does not know opens on Dziś, without that section's pages
    // (review of Z2, finding 9).
    final unknown = back.tabs.last;
    expect(unknown.section, DeskSection.dzis);
    expect(unknown.pages, isEmpty);
    expect(unknown.forward, isEmpty);
    expect(back.active, 1, reason: 'clamped to the last tab');
    expect(SavedTabs.decode(null), isNull);
    expect(SavedTabs.decode('not json'), isNull);
    expect(SavedTabs.decode('{"tabs":[]}'), isNull);
    expect(SavedTabs.decode('[1]'), isNull);
  });
}
