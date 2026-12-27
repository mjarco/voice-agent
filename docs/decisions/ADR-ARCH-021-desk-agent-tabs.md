# ADR-ARCH-021: desk-agent's tabs: one set of navigation providers per tab, every page written down as data

Status: Accepted
Decided in: assignment `2026-12-27-desk-tabs` of the workspace (exploration `2026-12/18-app-improvements`, Z2); design note `drafts/01-design.md` there
Adds to: [ADR-ARCH-001](./ADR-ARCH-001-riverpod-manual-providers.md), [ADR-ARCH-003](./ADR-ARCH-003-layered-feature-isolation.md), [ADR-ARCH-008](./ADR-ARCH-008-ephemeral-cross-feature-state.md)

## Context

desk-agent's window held one view: the rail of sections, the shown section and the pages it opened
on that section's navigator (`core/navigation.dart`: `selectedSectionProvider`, one navigator key
per section, the history of ⌘[, the unsaved-edit guard). The owner wants browser-like tabs: a tab
holds the whole view with the rail, data stays shared, and the tabs outlive a restart, each with its
section and its pages. Pages were pushed in about eighteen places as `MaterialPageRoute`s holding a
widget, so nothing could say which pages were open.

## Decision

1. **A tab is one set of the navigation providers.** Each tab owns a child `ProviderContainer` of
   the app's container that overrides the providers of one view: the shown section, the section
   navigators' keys, the back and forward history, the unsaved edit, the page request, the shortcut
   scopes and the conversation to open. Every other provider (matters, conversations, shopping, the
   client, the window mode) is not overridden, so Riverpod mounts it on the root container and every
   tab reads the same state. The tabs, their containers and the closed ones are held by
   `deskTabsProvider` on the root.
2. **The active tab is the ambient scope.** Its container also wraps the app's root navigator, so the
   window's keys, the macOS menu bar, the menu-bar popover and every dialog act on the active tab
   without knowing that tabs exist; each tab's own subtree is wrapped in its own container. Code
   running outside widgets (a provider such as the reminder tap) goes through `deskTabsProvider`.
3. **A background tab stays alive.** A tab is built the first time it is shown and then kept, hidden
   (`Offstage`, tickers off, out of focus), so a page, its typed text and an answer being written
   live on while another tab is shown. Its shortcut scopes do not answer.
4. **Every page is a `PageRequest`, written down as data.** The sealed `PageRequest`
   (`core/page_request.dart`) names every page kind with what rebuilds it (`toJson` / `fromJson`);
   a route carries its request in `RouteSettings.arguments`; an observer on each section navigator
   gives the tab its stack. A feature pushes its own pages through `pushDeskPage`; a page of another
   feature goes through `requestPage` to the shell; `buildDeskPage` (app level) builds any request,
   and its exhaustive switch keeps a new kind from being left out. What is only for the moment (a
   first message to send, a callback, a file opened for editing) is not written down: a page's
   `lasting` form, which is also what ⌘], ⇧⌘T and a new tab open, so going back to a page never
   sends or saves anything a second time. Forms and dialogs are not pages: they are not kept. A
   tab's kept pages are pushed over the section's first screen one a frame, never as initial
   routes (a route built under another before it was ever laid out breaks its text selection).
5. **Kept in the preferences, read before the first frame.** The tabs (each with its section, pages,
   back and forward), the active one and the closed ones are one JSON value in
   `shared_preferences` (`desk_tabs_v1`; a new format takes a new key), read before `runApp` and
   written half a second after a change and before the app quits (the tray's Quit, ⌘Q). A kept
   page (a restart, ⇧⌘T) whose thing is gone leaves, alone (the pages under it stay), and says so
   in the tab shown (a hidden tab's page leaves quietly); a page already closed by its own Usuń is
   left alone: a matter or a routine
   PA answers 404 for (`MatterNotFoundException`, `RoutineNotFoundException`), a folder or a file
   gone, a recipe no longer on PA's list, a conversation PA no longer has. PA unreachable is not
   "gone": the page stays with its own error. A page kind this version does not know is dropped; a
   section it does not know opens the tab on Dziś without that section's pages. A new
   conversation's draft becomes the conversation (`ConversationByIdPageRequest`) once PA names it,
   so the tab is kept as the thread. Only a page pushed is somewhere new for ⌘]: a menu or a
   dropdown pushed on the section's navigator is not.
7. **Opening elsewhere goes through two points.** A ⌘-click (armed from the press to just after the
   release) or ⌘↩ on a list row (armed around the row's open) is taken by `pushDeskPage` or the
   shell's page request, which open the page in a new tab behind the shown one, started as the
   shown one is with the page on top. A page that acts on opening (a first message, an editor) is
   never sent there. Something from outside the view (the popover's "go on", a reminder's tap)
   shows its section in the shown tab, or in a new tab when the shown one has an unsaved edit.
6. **The tab bar is drawn in Flutter**, above the rail, not as native macOS window tabs, which would
   each be a separate Flutter engine with its own state.

## Consequences

- A new page kind is a new `PageRequest` subclass plus its line in `buildDeskPage`; a push that skips
  `pushDeskPage` / `requestPage` makes a page that a restart does not bring back.
- A test that reads the navigation state of a pumped window reads the active tab's container
  (`activeTabContainer(root)`), not the root's.
- A provider that depends on a per-tab provider must be overridden per tab too, or Riverpod mounts
  it on the root and it reads the root's unused copy.
- Memory grows with the tabs left open: each keeps its built pages.
- A page opened after an `await` is not caught by a ⌘-click: it opens in place.
- Only the navigation providers are per tab. What a feature keeps of its view in its own root
  providers is one for all tabs: the place being edited (Miejsca), the pin shown (Pinezki),
  Finanse's view, preset, month and account, the charts' range and day. Two tabs on such a section
  show the same thing. Making one per tab means adding it to `viewScopedOverrides` with whatever
  reads it.
- ⌘↩ on a list row whose open is not a page (a shopping item's edit, a meal's correction, a pin)
  does what Enter does, in place.
- A hidden tab's pages keep their data providers alive: each change PA tells of is read again for
  every tab that shows it, and a snackbar a hidden tab shows appears in the tab shown.
- pa_core's routines repository throws `RoutineNotFoundException` (a `RoutinesGeneralException`,
  so every existing catch is unchanged) on a 404.
