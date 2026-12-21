# Manual test plan — the triage on the phone (A2)

**Design:** workspace `docs/explorations/2026-12/05-pa-worth/assignments/2026-12-21-triage-phone/drafts/01-design.md`; [ADR-NOTIF-004](../decisions/ADR-NOTIF-004-reminder-tap-resolves-a-triage.md); personal-agent ADR-CORE-138.
**Overall status:** pending
**Why now:** a reminder's tap and a swipe are device contracts the unit tests cannot hold.
**Time budget:** 30 min.
**What we are testing:** the triage's reminder opens its talk; Dziś and the agenda mark a triage and put it off with a reason; the bar on Sprawa and its thread.

Status legend: see [p040-agenda-notifications.md](p040-agenda-notifications.md).

| Case | Status |
|---|---|
| S1 | pending |
| S2 | pending |
| T1 | pending |
| T2 | pending |
| T3 | pending |
| T4 | pending |
| T5 | pending |
| T6 | pending |

## Setup

- **S1** — A personal-agent with A1 (thought-agent#669) and `PA_TRIAGE=on`, with at least one quiet matter (no entry for 7 days). On a dev PA: `make pa-dev-import NAME=<wt>`, then `PA_TRIAGE=on PA_MCP_SOCKET=/tmp/pa-8898/mcp.sock make pa-dev NAME=<wt>`. **Status:** pending
- **S2** — This build on the phone, pointed at that PA; notifications allowed. **Status:** pending

## Cases

- **T1 — the reminder opens the talk.** **Status:** pending
  - **Do:** 1. Move a triage's commitment to two minutes from now (`PATCH /api/v1/routines/<routine_id>` with `start_time`). 2. Open the agenda once, so it reconciles. 3. Wait for the reminder; tap it.
  - **Why:** ADR-NOTIF-004 items 1–2.
  - **Expected:** a thread "Nowa rozmowa w tej sprawie" opens, the owner's line "Triaż: zajmijmy się tą sprawą." is sent, and PA asks what blocks the matter; the bar "Triaż · …" shows with "Przełóż".
  - **On failure:** the payload (`pendingNotificationRequests`), the route `/reminder/:routineId` in `router.dart`, `GET /triages?state=open` reachable.
- **T2 — another reminder still opens the agenda.** **Status:** pending
  - **Do:** as T1 with an ordinary timed task.
  - **Why:** ADR-NOTIF-004 item 2.
  - **Expected:** the agenda opens.
  - **On failure:** `ReminderTapScreen`.
- **T3 — offline the tap goes to the agenda.** **Status:** pending
  - **Do:** as T1, with the phone in flight mode at the tap.
  - **Why:** ADR-NOTIF-004 item 3.
  - **Expected:** the agenda within 5 s.
  - **On failure:** the timeout in `ReminderTapScreen`.
- **T4 — Dziś.** **Status:** pending
  - **Do:** on Dziś find the triage's row; swipe it left; pick a reason, write a word, pick "Za tydzień"; tap Przełóż.
  - **Why:** decision 3 of the cut (Postpone everywhere) and 5 (a reason).
  - **Expected:** the row shows the pill "triaż" and why; the left swipe says "Przełóż"; after it the snackbar "Przełożone na …", the row goes, and `GET /triages?state=all` shows `postponed` with the reason, the word, the day and `outcome_source: phone`.
  - **On failure:** `postponeTriage`, `ApiTriages.postpone`.
- **T5 — the agenda.** **Status:** pending
  - **Do:** open a triage's task in the agenda; tap Porozmawiaj; go back; tap Przełóż and cancel the sheet.
  - **Why:** the marks of A2.
  - **Expected:** the label "triaż", the buttons Porozmawiaj and Przełóż, no Skip; Porozmawiaj opens the talk; a cancelled sheet changes nothing.
  - **On failure:** `_RoutineItemTile`.
- **T6 — the talk closes the triage.** **Status:** pending
  - **Do:** in the talk of T1 agree to a small step with a day and an hour.
  - **Why:** the bar follows the triage's state.
  - **Expected:** after PA's reply the bar goes; the step is in the agenda on its day, joined to the matter.
  - **On failure:** the refresh after a reply in `thread_screen.dart` (`agendaChangesProvider`).

## When this plan is done

All cases are must-pass; T3 may be skipped if flight mode also stops the notification.
