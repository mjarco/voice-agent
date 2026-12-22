# ADR-NOTIF-005: Reminders sound 3 minutes before timed events and commitments

Status: Accepted (desk-agent A6,
`docs/explorations/2026-11/27-pa-macos-app/assignments/2026-12-22-a6-reminders/`).
Amends [ADR-NOTIF-001](./ADR-NOTIF-001-diff-based-reconciliation-with-id-partitioning.md)
rule 5 (a new reserved id range) and the firing time of routine reminders
(ADR-NOTIF-002 keeps the routine id formula).

## Context

The owner's desk-agent exploration ([27-pa-macos-app](../../../../docs/explorations/2026-11/27-pa-macos-app/))
set one reminder rule for both apps (To-decide 2, answer (a); owner M7): *a
sound three minutes before a timed event or a commitment with a time*. Until
A6 the `AgendaNotificationScheduler` (shared in `pa_core`) scheduled a reminder
only for a **routine occurrence with a start time**, firing **at** that time,
and ignored calendar meetings. So a commitment sounded as it began — no lead —
and a meeting with a time gave no reminder at all.

The reconciler is shared, so the rule lands on both the phone (voice-agent) and
the Mac app (desk-agent) at once.

## Decision

1. **Lead time.** A timed reminder fires `reminderLead = 3 minutes` **before**
   the item's start, not at it. If that instant is already past (the item is
   less than the lead away, or over), nothing is scheduled — a late buzz is
   worse than none.

2. **Timed events are in scope.** `calendarItems` with `allDay == false` now
   get a reminder, 3 minutes before `start`, keyed by `uid|start`. All-day
   entries carry no clock time and are skipped. Meeting reminders are **not**
   gated by a hands-free session (an external meeting is worth the
   interruption); routine reminders stay gated, as before (P040).

3. **Sound.** Both kinds use the plugin's default (audible) presentation: these
   are the time-critical heads-up. A6 adds **no** silent per-item notification
   stream — the orange menu-bar status (A4) and the Dziś screen already give
   the glanceable, silent view, and a sound for every agenda item is the spam
   the owner ruled out (M5). The notification port is unchanged.

4. **Reserved id range (amends ADR-NOTIF-001 rule 5).** Calendar-meeting
   reminders own **`100_000–999_999`**, disjoint from the summaries
   (`1000–1003`), arrival alerts (`1_000_000+`, ADR-NOTIF-003), the reserved
   action-item range (`2_000_000+`) and routine reminders (`3_000_000+`). The
   routine range already spans everything above 3M, so the new kind takes free
   space below it. Id = `100_000 + crc32(uid|start) % 900_000`.

## Consequences

- The change is entirely in `AgendaNotificationScheduler._computeDesired`
  (pure) plus the new id helper; the `NotificationService` port, the single
  writer and the diff reconciliation (ADR-NOTIF-001) are untouched, so the
  snapshot/diff invariants still hold.
- Delivery (a real sound at the right instant, a meeting reminder firing) is a
  device-only contract: verified by the manual plan
  [`p040-agenda-notifications.md`](../manual-tests/p040-agenda-notifications.md)
  (extended for A6) on the Pixel, and on the Mac by the ws-mac-check pass.
- A meeting whose `start` is less than 3 minutes away when the agenda is
  fetched gets no reminder; this matches the routine rule and is acceptable.
- If the owner later wants a silent digest of untimed items, it is a new kind
  with its own range and a port flag — not reopened here.
