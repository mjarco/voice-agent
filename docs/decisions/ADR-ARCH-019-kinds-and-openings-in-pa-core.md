# ADR-ARCH-019: Kinds and the log of openings: one queue and one watch in pa_core, drawn by each app

Status: Accepted
Decided in: assignments `2026-12-26-p4-kinds-apps` and `2026-12-26-p5-openings` of the workspace (exploration `2026-12/14-recent-activity`)
Uses: ADR-CORE-156 and ADR-CORE-157 of personal-agent
Adds to: [ADR-ARCH-003](./ADR-ARCH-003-layered-feature-isolation.md), [ADR-ARCH-004](./ADR-ARCH-004-stub-provider-pattern.md), [ADR-ARCH-008](./ADR-ARCH-008-ephemeral-cross-feature-state.md)

## Context

personal-agent now knows what kind of thing a commitment and a matter is, how much it matters and
what a passed date means for it, and keeps a log of what the owner opened. The phone and desk-agent
both show the first and both write the second.

## Decision

1. **The colour of a passed date comes from `tone`, not from `overdue`.** `Lateness` in pa_core has
   four values: a deadline (red), another date (orange), an idea (not late), and `plain`: overdue from
   a server that sends no tone, drawn as each app drew it before. `GET /routines` sends no tone, so
   there it is read from the kind.
2. **A guess looks like a guess.** PA's kind carries "?"; choosing the same kind confirms it. The
   words, the questions and their order come from `GET /kinds`; the apps keep no list of their own,
   and without it offer no choice; while PA cannot be reached they ask again every 30 seconds.
3. **An answer typed is kept** with Enter, when the cursor leaves it, or with its page or sheet, so
   leaving never drops it. A refused one stays unsent and goes out at the next of these. While the
   page is read again it stays on the screen, with the field being typed in.
4. **An opening is five seconds in view**, once per stay. `OpeningWatch` wraps a page, draws nothing,
   and counts by a one-second clock only while the page's tickers run (not covered, not on a hidden
   tab) and the app is in front; short looks do not add up. A page shown again counts again only if another thing counted
   between.
5. **The queue is on the device** (`OpeningsLog`, SharedPreferences, at most 2000): sent with its own
   times and ids, in parts of 200, at the start (the app's root watches it), on return to the front and at each opening. It is
   dropped when personal-agent took it or refused it for good, an older one without the log too; an
   unreachable PA or a refused token keeps it.
6. **Unbound means silent.** `openingsLogProvider` is null by default: a widget test or an app
   without the log starts no clock.

## Consequences

- Each app draws its own mark, editor and list; pa_core holds what they mean.
- What the owner opened goes to personal-agent only, never to telemetry.
- A page opened for less than five seconds leaves no trace, and neither does a file opened in the
  system's own app on the phone. desk-agent counts the latter when it is opened.
