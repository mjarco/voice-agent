# ADR-NOTIF-004: A reminder's tap resolves through `/reminder/<routine_id>`, so a triage opens its talk

Status: Accepted
Decided in: assignment 2026-12-21-triage-phone (A2 of the triage of stuck matters, workspace docs)
Amends: the payload of routine reminders in [ADR-NOTIF-001](./ADR-NOTIF-001-diff-based-reconciliation-with-id-partitioning.md) (`/agenda`)

## Context

personal-agent makes triage commitments (its ADR-CORE-138): a timed one-off "Triaż: <matter>" in one of two daily slots. Its reminder is meant to open the matter's talk, not the agenda. A triage is known only from `GET /api/v1/triages`, by its `routine_id`; the agenda says nothing of it. The reminders are reconciled in two places, the agenda screen and the background refresh (ADR-PLATFORM-007), and neither reads the triages.

## Decision

1. Every routine reminder's payload is `/reminder/<routine_id>` (it was `/agenda`).
2. That route reads the open triages: the commitment of one opens its talk (a new thread on its matter, with the owner's first line); any other goes to `/agenda`, as before.
3. Offline, on an error, or after 5 s without an answer, it goes to `/agenda`.

## Rationale

The scheduler and the background isolate stay unaware of triages; the decision is taken at the tap, with fresh data. The cost is one read of `/triages` per tap.

## Consequences

- Reminders an older build queued keep `/agenda` until the next reconcile replaces them (the payload is part of the diff).
- A tap waits for PA up to 5 s before the agenda shows.
