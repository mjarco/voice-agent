# ADR-NET-012: pinned matters on Dziś, and each chat's settings set in desk-agent

Status: Accepted

## Context

The owner wants a training plan, a report of each workout and hints for the
next one to live in one matter that never ends and is always on Dziś
(workspace exploration `2026-12/17-standing-matters`, assignment
`2026-12-26-standing-matters`). personal-agent pins a matter
(ADR-CORE-158: `standing`, `state_line` on the matter; `matters.pinned` in
`GET /today`) and keeps the owner's configuration of each chat
(ADR-CHAT-159: tool groups and instructions, `/chat-settings/{day|diet}` and
`/matters/{id}/chat-settings`). The owner decided: the configuration is
edited in desk-agent on the Mac; the pinned matter is shown on Dziś of the
phone and of desk-agent, the glasses and the home-screen widget later; no
adding an entry from the phone for now.

## Decision

1. **pa_core reads the new fields**, all optional: `MatterSummary.standing`,
   `standingAt`, `stateLine`, `stateLineAt`; `TodayMatters.pinned` with
   `TodayMatter.lineAt`. An older server sends none: nothing is pinned.
2. **`editMatter` takes `standing` and `stateLine`**, sent only when given
   (`PATCH /matters/{id}`).
3. **A chat's settings** are a feature of pa_core (`features/chat_settings`):
   `ChatRef` names the chat (`DayChat`, `DietChat`, `MatterChat`), `fetch`
   reads it, `save` replaces it whole; groups `null` mean the chat's default.
   A 404 says the server is older.
4. **Dziś of both apps** shows "Przypięte" first, above everything else, one
   row per pinned matter with its line; a tap (Enter in desk-agent) opens the
   matter. The matters in progress stay as they were.
5. **desk-agent's matter page** has a pin in its bar (Przypnij na Dziś /
   Odepnij), the line of state as a field of a pinned matter, and a button
   for the settings of its chat: a checkbox per group, "Domyślne narzędzia",
   the instructions. The chosen groups equal to the default are saved as the
   default, so the chat follows the default as it changes.
6. **desk-agent's Ustawienia** has "Rozmowy": the same settings for Dzień and
   Jedzenie.
7. The add-entry dialog of desk-agent asks for "jedno zdanie albo cała
   relacja" and grows to 16 lines: a report is one entry (ADR-CORE-158).

## Consequences

- The phone neither pins nor configures: both are on the Mac, by the owner's
  word; the phone only shows.
- The list of groups and their labels are personal-agent's; the apps draw
  what it sends.
