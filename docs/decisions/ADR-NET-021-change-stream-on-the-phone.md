# ADR-NET-021: The phone listens to the change stream while it is on screen

Status: Accepted
Relates to: ADR-NET-020 (desk-agent listens; its point 4 said the phone does not yet), ADR-ARCH-008 (screens kept alive read again on a counter)

## Context

The phone keeps its tabs alive and read them again after its own writes and after an answered turn.
A task ticked on the desk or on the glasses, a file or a matter the agent changed, showed only after
a pull. personal-agent names the changed areas on `GET /api/v1/changes` (its ADR-API-161) and
`pa_core` has the listener since ADR-NET-020.

## Decision

1. **Only on screen.** `paChangesBridgeProvider` (`core/providers/pa_changes_provider.dart`) listens
   while the app is in the foreground and closes the stream 15 s after it leaves. Coming back opens a
   new one, whose hello reads everything shown again. Nothing listens in the background: reminders
   and arrivals have their own paths.
2. **The counters stay.** A notice raises the counters the screens already follow (commitments,
   matters, shopping, diet); pins, conversations and finances, which had none, follow the notice
   itself with `listenToArea`.
3. **Notices within 0.7 s are one read**, as one chat turn writes for a while.
4. **The area `today` is not passed on.** It names a written day story, and reading the day's story
   may have it written: passing it on could loop.
5. An open conversation is not read again on a notice, as on the desk.

## Consequences

- A screen reads again after its own write and once more on the notice: one more small read.
- An older personal-agent answers 404 and is asked again at most every 30 s while on screen.
- One connection stays open while the app is on screen; its cost on battery is not measured.
