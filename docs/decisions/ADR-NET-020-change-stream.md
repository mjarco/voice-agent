# ADR-NET-020: desk-agent reads again what personal-agent says changed

Status: Accepted

## Context

desk-agent read personal-agent when a view opened and after its own writes.
A change made elsewhere — the agent writing a file in a matter's chat, the
phone ticking a task, a job in the background — showed only after ⌘R, and a
matter's files not even then (workspace exploration
`2026-12/18-app-improvements`, assignment `2026-12-27-desk-small-things`; the
owner's commitment "Prześledzić odświeżanie widoków. Np. po dodaniu pliku
przez agenta nie wyświetla się w swojej sekcji", and the answer "2. b": PA
tells clients about changes now). personal-agent's ADR-API-161 opens
`GET /api/v1/changes`, a server-sent stream naming the areas that changed.

## Decision

1. **pa_core listens** (`core/changes/pa_changes.dart`): `PaChangesListener`
   keeps one stream open, connects again after a drop (1 s, 2 s, 4 s … at
   most 30 s) and passes on `PaChange` notices; a hello opens every
   connection. `SseClient.get` reads a stream with GET; one UTF-8 decoder per
   stream; a refused stream is an `ApiResult`, not a JSON error.
2. **desk-agent counts per area** (`core/changes/pa_changes_provider.dart`):
   each notice raises its areas' counters; a hello after the first, or
   `all`, raises the counter of everything. A read names the areas it shows
   with `watchAreas(ref, [...])` and is read again when one moves — the
   lists, a matter, its tasks, files, Dziś, the agenda, pins, places, diet,
   finance, charts, triages and progress.
3. **Not read again on a notice**: a conversation's thread while it is open
   (it reads itself after every turn and may be writing an answer), and a
   conversation's summary (a model call).
4. **The listener runs while the window lives** and only with an address
   set; the phone does not listen yet.

## Consequences

- A view reads again after its own write and again on the notice that
  follows it: one more read, no flicker (`skipLoadingOnReload`).
- An older personal-agent answers 404: the listener tries again every 30 s
  and nothing else changes.
- Widget tests that set an address override `paChangesListenerProvider`.
