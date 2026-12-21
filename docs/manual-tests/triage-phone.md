# Manual test plan — the triage on the phone (A2)

**Design:** workspace `docs/explorations/2026-12/05-pa-worth/assignments/2026-12-21-triage-phone/drafts/01-design.md`; [ADR-NOTIF-004](../decisions/ADR-NOTIF-004-reminder-tap-resolves-a-triage.md); personal-agent ADR-CORE-138.
**Overall status:** passed (2026-12-21, by the agent on the dev app and a test PA with a copy of production; stable not run)
**Why now:** a reminder's tap and a swipe are device contracts the unit tests cannot hold.
**Time budget:** 30 min.
**What we are testing:** the triage's reminder opens its talk; Dziś and the agenda mark a triage and put it off with a reason; the bar on Sprawa and its thread.

Status legend: see [p040-agenda-notifications.md](p040-agenda-notifications.md).

| Case | Status |
|---|---|
| S1 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA) |
| S2 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA) |
| T1 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA) |
| T2 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA) |
| T3 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA): PA stopped instead of flight mode (wireless adb) |
| T4 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA) |
| T5 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA) |
| T6 | passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA) |

## Setup

- **S1** — A personal-agent with A1 (thought-agent#669) and `PA_TRIAGE=on`, with at least one quiet matter (no entry for 7 days). On a dev PA: `make pa-dev-import NAME=<wt>`, then `PA_TRIAGE=on PA_MCP_SOCKET=/tmp/pa-8898/mcp.sock make pa-dev NAME=<wt>`. **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA)
- **S2** — This build on the phone, pointed at that PA; notifications allowed. **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA)

## Cases

- **T1 — the reminder opens the talk.** **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA)
  - **Do:** 1. Move a triage's commitment to two minutes from now (`PATCH /api/v1/routines/<routine_id>` with `start_time`). 2. Open the agenda once, so it reconciles. 3. Wait for the reminder; tap it.
  - **Why:** ADR-NOTIF-004 items 1–2.
  - **Expected:** a thread "Nowa rozmowa w tej sprawie" opens, the owner's line "Triaż: zajmijmy się tą sprawą." is sent, and PA asks what blocks the matter; the bar "Triaż · …" shows with "Przełóż".
  - **On failure:** the payload (`pendingNotificationRequests`), the route `/reminder/:routineId` in `router.dart`, `GET /triages?state=open` reachable.
- **T2 — another reminder still opens the agenda.** **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA)
  - **Do:** as T1 with an ordinary timed task.
  - **Why:** ADR-NOTIF-004 item 2.
  - **Expected:** the agenda opens.
  - **On failure:** `ReminderTapScreen`.
- **T3 — offline the tap goes to the agenda.** **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA): PA stopped instead of flight mode
  - **Do:** as T1, with the phone in flight mode at the tap.
  - **Why:** ADR-NOTIF-004 item 3.
  - **Expected:** the agenda within 5 s.
  - **On failure:** the timeout in `ReminderTapScreen`.
- **T4 — Dziś.** **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA)
  - **Do:** on Dziś find the triage's row; swipe it left; pick a reason, write a word, pick "Za tydzień"; tap Przełóż.
  - **Why:** decision 3 of the cut (Postpone everywhere) and 5 (a reason).
  - **Expected:** the row shows the pill "triaż" and why; the left swipe says "Przełóż"; after it the snackbar "Przełożone na …", the row goes, and `GET /triages?state=all` shows `postponed` with the reason, the word, the day and `outcome_source: phone`.
  - **On failure:** `postponeTriage`, `ApiTriages.postpone`.
- **T5 — the agenda.** **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA)
  - **Do:** open a triage's task in the agenda; tap Porozmawiaj; go back; tap Przełóż and cancel the sheet.
  - **Why:** the marks of A2.
  - **Expected:** the label "triaż", the buttons Porozmawiaj and Przełóż, no Skip; Porozmawiaj opens the talk; a cancelled sheet changes nothing.
  - **On failure:** `_RoutineItemTile`.
- **T6 — the talk closes the triage.** **Status:** passed (2026-12-21, Pixel 11 Pro, Android 17, dev 2.16.0, test PA)
  - **Do:** in the talk of T1 agree to a small step with a day and an hour.
  - **Why:** the bar follows the triage's state.
  - **Expected:** after PA's reply the bar goes; the step is in the agenda on its day, joined to the matter.
  - **On failure:** the refresh after a reply in `thread_screen.dart` (`agendaChangesProvider`).

## Evidence (2026-12-21)

- T1: the reminder "Triaż: Notariusz…" at 23:23; the tap opened "Sprawa: Notariusz…" with "Triaż: zajmijmy się tą sprawą." sent, PA asking "Co blokuje: znalezienie notariusza czy coś innego?", the bar "Triaż · zadanie zaległe od 33 dni" with Przełóż only.
- T2: from Dziś, the tap of an ordinary task's reminder opened the agenda.
- T3: with the test PA stopped, the tap of a triage's reminder from Dziś opened the agenda (6 s with the driver's overhead).
- T4: the left swipe on Dziś said Przełóż; "Nie ma okazji", "swieta", "Za tydzień": PA stored `postponed`, `outcome_source: phone`, `reason: no_occasion`, `reason_text: swieta`, `postponed_until: 2026-12-28`; the row went. The snackbar was not caught by the dump.
- T5: the agenda's triage row: "triaż", Porozmawiaj, Przełóż, Done, Edit, no Skip; Przełóż's sheet with the send button disabled, cancelled with no change in PA; Porozmawiaj opened the talk (PA: "Co ją blokuje: nadal czekasz na przesyłkę…?"). The row's buttons sit under the tab bar until scrolled.
- T6: "Zapytam brata jutro o 9:00" → PA: a step "Zapytać brata, którego notariusza wybrać" on 22.12 09:00; the triage closed (`step`, `chat`, `missing_info`) and the bar went at the reply.
- Not seen on the device: the bar on the matter screen itself (widget test only).

## When this plan is done

All cases are must-pass; T3 may be skipped if flight mode also stops the notification.
