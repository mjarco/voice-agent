# Architecture Decision Records

This directory contains architectural decisions for the voice-agent mobile app.
Each ADR documents one significant decision: the context that forced it, the option chosen, and the trade-offs accepted.

## What belongs in an ADR

We follow Michael Nygard's original definition: an ADR captures a decision that
affects the system's **structure, non-functional characteristics, dependencies,
interfaces, or construction techniques** — in short, a decision that would be
costly to reverse (Grady Booch) or that you wish you could get right early
(Martin Fowler).

A good litmus test: *would someone in the future wonder "why did we do it this
way?" and not find the answer in the code or git history?* If yes, write an ADR.

**In scope:**

- Domain model decisions — how concepts are represented, what they mean, and how they relate
- Data model choices (e.g. separate field vs embedding in an existing structure)
- Persistence strategies (SQLite schema design, storage backend selection)
- Architecture boundary and package layout decisions
- Integration patterns (sync vs async, file-based vs streaming)
- Interface contracts that constrain future evolution
- Platform-specific decisions (audio session categories, permission handling)

**Out of scope:**

- Adding or removing individual screens or routes (documented in router.dart)
- Bug fixes, refactors, and implementation details recoverable from code and git
- Temporary workarounds or experiments
- Decisions already captured in external standards or libraries

## Format

Each ADR uses the Context / Decision / Rationale / Consequences structure. Keep them concise
and focused on a single decision. See any existing ADR for reference.


### ARCH — Architecture & Dependency Injection

| ADR | Title | Status |
| --- | ----- | ------ |
| [ADR-ARCH-001](ADR-ARCH-001-riverpod-manual-providers.md) | Riverpod with manual providers, no codegen | Accepted |
| [ADR-ARCH-002](ADR-ARCH-002-gorouter-stateful-shell-route.md) | GoRouter with StatefulShellRoute navigation | Accepted (amended by ADR-ARCH-012, ADR-ARCH-013) |
| [ADR-ARCH-003](ADR-ARCH-003-layered-feature-isolation.md) | Layered architecture with strict feature isolation | Accepted |
| [ADR-ARCH-004](ADR-ARCH-004-stub-provider-pattern.md) | Stub provider pattern for incremental delivery | Accepted |
| [ADR-ARCH-005](ADR-ARCH-005-app-config-in-core.md) | App configuration ownership in core layer | Accepted |
| [ADR-ARCH-006](ADR-ARCH-006-domain-port-pattern.md) | Domain port pattern for platform services | Accepted |
| [ADR-ARCH-007](ADR-ARCH-007-async-db-init-before-runapp.md) | Async DB init before runApp | Accepted |
| [ADR-ARCH-008](ADR-ARCH-008-ephemeral-cross-feature-state.md) | Ephemeral cross-feature state via core StateProvider | Accepted |
| [ADR-ARCH-012](ADR-ARCH-012-matters-tab-routines-in-agenda.md) | Sprawy take the Routines tab; routines are managed inside the Agenda | Accepted (amended by ADR-ARCH-013) |
| [ADR-ARCH-013](ADR-ARCH-013-today-tab-record-off-the-shell.md) | The app opens on Dziś; Record leaves the shell and the mic lives in a field | Accepted |
| [ADR-ARCH-019](ADR-ARCH-019-kinds-and-openings-in-pa-core.md) | Kinds and the log of openings: one queue and one watch in pa_core, drawn by each app | Accepted |
| [ADR-ARCH-021](ADR-ARCH-021-desk-agent-tabs.md) | desk-agent's tabs: one set of navigation providers per tab, every page written down as data | Accepted |

### AUDIO — Audio, STT & Recording

| ADR | Title | Status |
| --- | ----- | ------ |
| [ADR-AUDIO-001](ADR-AUDIO-001-16khz-mono-wav-format.md) | 16kHz mono PCM WAV as canonical audio format | Accepted |
| [ADR-AUDIO-002](ADR-AUDIO-002-cloud-stt-groq.md) | Cloud STT via Groq replacing on-device Whisper | Accepted |
| [ADR-AUDIO-003](ADR-AUDIO-003-local-vad-chunked-stt.md) | Local VAD with chunked cloud STT for hands-free | Accepted |
| [ADR-AUDIO-004](ADR-AUDIO-004-separate-hands-free-model.md) | Separate hands-free session model | Accepted |
| [ADR-AUDIO-005](ADR-AUDIO-005-microphone-exclusivity-file-ownership.md) | Microphone exclusivity and WAV file ownership | Accepted |
| [ADR-AUDIO-006](ADR-AUDIO-006-immutable-vad-config.md) | Session-scoped immutable VAD configuration | Accepted |
| [ADR-AUDIO-007](ADR-AUDIO-007-ios-ambient-audio-session.md) | iOS ambient audio session category for playback | Accepted |
| [ADR-AUDIO-008](ADR-AUDIO-008-eager-audio-file-deletion.md) | Eager audio file deletion after transcription | Accepted |
| [ADR-AUDIO-012](ADR-AUDIO-012-android-media-button-routing.md) | Android media-button routing: claim with a burst of silence, one session per engine | Accepted |
| [ADR-AUDIO-018](ADR-AUDIO-018-dictation-into-a-field.md) | Dictation into a field takes push-to-talk's path and is not an utterance | Accepted |

### DATA — Storage & Persistence

| ADR | Title | Status |
| --- | ----- | ------ |
| [ADR-DATA-001](ADR-DATA-001-sqlite-sqflite-raw-sql.md) | SQLite via sqflite with raw SQL, no ORM | Accepted |
| [ADR-DATA-002](ADR-DATA-002-sync-queue-delete-on-sent.md) | Sync queue state machine with delete-on-sent | Accepted |
| [ADR-DATA-003](ADR-DATA-003-plain-dart-models.md) | Plain Dart models with manual serialization | Accepted |
| [ADR-DATA-004](ADR-DATA-004-credential-storage-split.md) | Credential storage split | Accepted |
| [ADR-DATA-005](ADR-DATA-005-device-id-uuidv4.md) | Device ID as UUIDv4 in SharedPreferences | Accepted |
| [ADR-DATA-006](ADR-DATA-006-permanent-failure-attempt-override.md) | Permanent failure discrimination via attempt count override | Accepted |

### NET — Network & Sync

| ADR | Title | Status |
| --- | ----- | ------ |
| [ADR-NET-001](ADR-NET-001-dio-sealed-error-classification.md) | Dio HTTP client with sealed ApiResult error classification | Accepted |
| [ADR-NET-002](ADR-NET-002-foreground-only-sync.md) | Foreground-only sync with no background processing | Accepted |
| [ADR-NET-003](ADR-NET-003-sse-streaming-client.md) | SSE streaming client | Accepted |
| [ADR-NET-004](ADR-NET-004-app-version-sync-header.md) | Report installed app version via X-App-Version sync header | Accepted |
| [ADR-NET-005](ADR-NET-005-location-log-background-upload.md) | The location log uploads in the background | Accepted |
| [ADR-NET-006](ADR-NET-006-places-local-copy-and-queue.md) | Places are written on the phone first and sent while the app is in use | Accepted |
| [ADR-NET-007](ADR-NET-007-armed-triggers-pulled-in-background.md) | Armed triggers are pulled in the background, and geofences come from them | Accepted; item 6 superseded by NOTIF-003 |
| [ADR-NET-008](ADR-NET-008-utterance-subject.md) | An utterance carries the subject of the screen it was said on, read when it ends and kept with the transcript | Accepted |
| [ADR-NET-009](ADR-NET-009-diet-subject-and-meal-card.md) | The diet's screens are Jedzenie; a meal a reply logged stands as a card with Popraw and Cofnij | Accepted |
| [ADR-NET-010](ADR-NET-010-day-story-and-evening-queue.md) | The day's story and the evening queue | Accepted |
| [ADR-NET-011](ADR-NET-011-glasses-documents.md) | voice-agent writes documents for the glasses: a shop's arrival, a meal with its Cofnij, an utterance queued | Accepted |
| [ADR-NET-012](ADR-NET-012-pinned-matters-and-chat-settings.md) | Pinned matters first on Dziś of both apps; each chat's tools and instructions set in desk-agent | Accepted |
| [ADR-NET-020](ADR-NET-020-change-stream.md) | desk-agent listens to personal-agent's change stream (`/changes`) and reads again the views of the areas named; pa_core's `PaChangesListener` | Accepted |

### NOTIF — Local Notifications

| ADR | Title | Status |
| --- | ----- | ------ |
| [ADR-NOTIF-001](ADR-NOTIF-001-diff-based-reconciliation-with-id-partitioning.md) | Local notifications via diff-based reconciliation with reserved ID partitioning | Proposed; id formula superseded by NOTIF-002; rules 2 and 5 amended by NOTIF-003; reminder payload amended by NOTIF-004 |
| [ADR-NOTIF-002](ADR-NOTIF-002-routine-reminder-key.md) | Routine reminders keyed by routine and day, within the 32-bit id range | Accepted |
| [ADR-NOTIF-003](ADR-NOTIF-003-arrival-alerts-posted-natively.md) | Arrival alerts are posted natively, a second writer of notifications | Accepted; item 6 fulfilled by PR #399 |
| [ADR-NOTIF-004](ADR-NOTIF-004-reminder-tap-resolves-a-triage.md) | A reminder's tap resolves through `/reminder/<routine_id>`, so a triage opens its talk | Accepted |

### PLATFORM — Mobile Platform & UX

| ADR | Title | Status |
| --- | ----- | ------ |
| [ADR-PLATFORM-001](ADR-PLATFORM-001-direct-save-without-review.md) | Direct save without review screen | Accepted |
| [ADR-PLATFORM-002](ADR-PLATFORM-002-cancel-on-background.md) | Cancel-on-background policy for recording | Accepted |
| [ADR-PLATFORM-003](ADR-PLATFORM-003-permission-via-record-package.md) | Microphone permission via record package | Accepted |
| [ADR-PLATFORM-009](ADR-PLATFORM-009-native-location-pipeline.md) | The location log runs natively, apart from Flutter | Accepted |
| [ADR-PLATFORM-010](ADR-PLATFORM-010-geofences-of-places.md) | Geofences of places run natively beside the location log | Accepted; items 1–2 superseded by ADR-NET-007 |
