# Voice Agent — Development Instructions for Claude Code

## Project Overview

Voice Agent is a mobile app that records voice, transcribes it via the Groq
cloud STT API (`whisper-large-v3-turbo`), and sends the transcript to the
user's own API endpoint.

**Platforms**: iOS 16+, Android SDK 24+ (Android 7.0).
**Architecture**: Layered (features / core / app).
**Language**: Dart 3.4+ / Flutter 3.22+.
**State management**: Riverpod (manual providers, no codegen).
**Navigation**: GoRouter with StatefulShellRoute.

## Workflow

The development workflow — GitHub-issue ledger, derived states, the three
owner gates, branch/PR/merge rules, ADR rules — is defined
once for all projects in the workspace root CLAUDE.md (one directory up).
This file covers only what is specific to this project.

### Repository layout — a pub workspace

This repo is a Dart **pub workspace** (since desk-agent A1,
`docs/explorations/2026-11/27-pa-macos-app/`). The phone app lives in
**`apps/voice_agent/`**; the repo root holds the workspace `pubspec.yaml`,
one `pubspec.lock` and `.dart_tool/` for every member, a delegating `Makefile`,
and this file. Paths in this document (`lib/…`, `test/…`, `android/app/…`,
`pubspec.yaml`) are **relative to `apps/voice_agent/`** unless they start with
`apps/` or `packages/`. **`packages/pa_core`** holds the shared
personal-agent domain (since A2): the data models, the PA client and live
stream, each feature's port and `api_*` repository, the day view, the reminder
reconciler, and the `Telemetry` facade — both apps import it as
`package:pa_core/…` (same sub-paths the app used, e.g.
`package:pa_core/core/models/today.dart`). The next member is
`apps/desk_agent` (the macOS/desktop app, A3).

- Run `flutter` commands from `apps/voice_agent/` (or `flutter pub get` once at
  the root to resolve the workspace).
- `make` at the repo root forwards every target to `apps/voice_agent`, so the
  workspace commands (`make -C projects/voice-agent verify`, `… test`, `… tag`,
  `… install-android`) are unchanged.

### Docs Map

- Design history (`Pnnn`, `0nn`) was deleted; read it from the tag:
  `git grep <term> pre-base-cut -- docs/proposals`. Citing the numbers in code
  comments, PRs, and docs is fine.
- `docs/decisions/` — ADRs (see Architecture Decision Records below).
- `docs/manual-tests/` — device verification runbooks (see Manual Test Plans).
- `docs/spikes/` — exploratory notes.
- `docs/observability.md` — dev telemetry reference.

---

## Architecture Rules — MANDATORY

These rules are non-negotiable. Every change must respect them.

### Escalation triggers (this project)

The workspace escalation list (costly-to-reverse work -> design note + ADR +
deep review) maps here to: sync-queue semantics, transcript durability,
database migrations with data-loss risk, microphone/audio-session ownership,
background execution behavior, navigation shell restructure, the permission
model, and personal-agent API contract changes.

### Dependency Rule

```
features/  →  core/  ←  app/
features/ do NOT import from other features/
```

- **core/** contains shared models, storage abstractions, network abstractions,
  and providers. It imports nothing from `features/` or `app/`.
- **features/** contains self-contained feature modules (recording, transcript,
  api_sync, history, settings). Each feature imports only from `core/` and from
  within its own directory. **Features never import from other features.**
- **app/** contains app-level configuration (router, theme, root widget). It
  imports from `core/` and `features/`.
- **`packages/pa_core`** (since A2) holds the shared personal-agent domain the
  app's `core/` and `features/` used to carry: the data models, the PA client
  and live stream, each feature's port + `api_*` repository, the day view, the
  reminder reconciler, and the `Telemetry` facade. The app imports it as
  `package:pa_core/…` and keeps presentation, storage, platform channels and
  the Riverpod wiring. **The same rule holds inside pa_core**: it imports
  nothing from the app, and its features never import each other.

**Violation of the dependency rule is a blocker. Never merge code that breaks it.**

### How to Verify

```bash
# Features must not import from other features
grep -r "import.*features/" apps/voice_agent/lib/features/recording/ | grep -v "features/recording" && echo "VIOLATION" || echo "OK"
grep -r "import.*features/" apps/voice_agent/lib/features/transcript/ | grep -v "features/transcript" && echo "VIOLATION" || echo "OK"
grep -r "import.*features/" apps/voice_agent/lib/features/api_sync/ | grep -v "features/api_sync" && echo "VIOLATION" || echo "OK"
grep -r "import.*features/" apps/voice_agent/lib/features/history/ | grep -v "features/history" && echo "VIOLATION" || echo "OK"
grep -r "import.*features/" apps/voice_agent/lib/features/settings/ | grep -v "features/settings" && echo "VIOLATION" || echo "OK"

# Core must not import features or app
grep -r "import.*features/" apps/voice_agent/lib/core/ && echo "VIOLATION" || echo "OK"
grep -r "import.*app/" apps/voice_agent/lib/core/ && echo "VIOLATION" || echo "OK"
```

### Directory Structure

```
# repo root: pubspec.yaml (workspace), Makefile (delegates), pubspec.lock, .dart_tool/
apps/voice_agent/           # the phone app (one workspace member)
  lib/
  app/                      # App-level config, theme, routes
    app.dart                # MaterialApp + ProviderScope + GoRouter
    router.dart             # StatefulShellRoute + all route definitions
    app_shell_scaffold.dart # Bottom navigation shell
  features/
    recording/              # Audio capture + STT
      data/                 # Service implementations (RecordingServiceImpl, GroqSttService)
      domain/               # Interfaces + models (RecordingService, SttService, RecordingState)
      presentation/         # UI + controllers (RecordingScreen, RecordingController)
    transcript/             # Review, edit, approve/cancel
    api_sync/               # Sync worker + providers
    history/                # Transcript history list
    settings/               # Settings screen + persistence
  core/
    models/                 # Shared data models (Transcript, SyncQueueItem, SyncStatus)
    storage/                # StorageService interface + SQLite implementation
    network/                # ApiClient, ConnectivityService
    providers/              # Shared providers (apiUrlConfiguredProvider, etc.)
    widgets/                # Widgets two features show (ShoppingProposalCard)
  main.dart                 # Entry point
```

Since **A2** the shared domain moved to `packages/pa_core/` (same sub-paths):
`core/models`, `core/network` (ApiClient, SseClient, ConnectivityService),
`core/subject`, the notifications reconciler + its `NotificationService` port,
the `Telemetry` facade (`core/observability/telemetry.dart`), and each PA
feature's `domain/` + `data/` (agenda, matters, shopping, today, chat, diet,
routines, pins, and the non-platform part of places). The app keeps each
feature's `presentation/`, `core/storage`, `core/providers`, the platform
channels (place reading, arrival tap), `local_notification_service`, the
OTel/native telemetry backends, and app wiring. Tests of the moved code live
in `packages/pa_core/test/`; shared fakes in `packages/pa_core/lib/testing/`.

### Layer Guidelines

- **Domain types** (in `features/*/domain/`) are abstract interfaces and sealed
  state classes. No platform imports, no persistence logic.
- **Data implementations** (in `features/*/data/`) implement domain interfaces.
  This is the only place that imports platform packages (`record`, `dio`, Groq REST client).
- **Presentation** (in `features/*/presentation/`) contains screens, controllers
  (StateNotifier), and Riverpod providers. Controllers depend on domain interfaces,
  never on data implementations directly.
- **Core models** are plain Dart classes with `fromMap`/`toMap` for SQLite
  serialization. No codegen (no freezed, no json_serializable).
- Never put business logic in data implementations. If an adapter is doing more
  than format conversion + platform call, the logic belongs in the controller or
  domain layer.

### Architecture Decision Records (ADRs)

Architectural decisions are tracked in `docs/decisions/` as ADR files.

- ADR naming: `ADR-<CAT>-<NNN>-<short-description>.md`, where `<CAT>` is a
  category prefix (`ARCH`, `AUDIO`, `DATA`, `NET`, `NOTIF`, `OBS`, `PLATFORM`).
- New ADRs merge in the same PR as the change they justify and are born
  Accepted; supersede rather than edit.
- When modifying code, check relevant ADRs for constraints.

---

## Verification Gates

```bash
make verify-changed  # dev loop: analyze + the tests of the modules you touched
make verify          # analyze + the full suite
```

- **While building**, `make verify-changed` must pass before each commit. It
  runs the tests of every module the branch touches since `origin/main`
  (`lib/features/agenda/…` → `test/features/agenda/`, see
  `scripts/test-changed.sh`) and falls back to the full suite when a shared
  file changed (`pubspec.yaml` beyond its version, `pubspec.lock`,
  `test/helpers/`, `assets/`).
- **The full `make verify`** must pass before the PR goes ready, before every
  push to a ready PR, and after a rebase onto `main`. Its output is the verify
  evidence of the PR.
- Docs-only changes need neither.
- Narrower still while iterating: `flutter test test/features/agenda` or one
  file. `make test-times` lists the slowest test files; a file that waits on
  real time (`Future.delayed`, timers) belongs on `fakeAsync`.

Before committing, also verify:

- Architecture dependency rule is respected (no cross-feature imports)
- New code has tests
- No hardcoded secrets, tokens, or credentials
- No TODO without a linked issue
- No debugging artifacts (`print()`, `debugPrint()`)
- Version bumped in `pubspec.yaml` per **Versioning & Releases** (skip only for
  docs/test/CI-only changes)

---

## Testing Strategy

### Test Placement

```
test/
  app/                          # App-level tests (router, shell, smoke)
  core/
    models/                     # Model serialization round-trip tests
    storage/                    # Integration tests with in-memory SQLite
  features/
    recording/
      data/                     # Unit tests for service implementations (mocked platform)
      presentation/             # Controller state-transition tests, widget tests
    transcript/                 # Widget tests for review screen
    api_sync/                   # Sync worker tests (mocked storage + HTTP)
    history/                    # List rendering, pagination, action tests
    settings/                   # Service persistence tests, widget tests
```

### Test Conventions

- Use `flutter_test` (standard Flutter testing).
- Use `mocktail` or Riverpod overrides for mocking dependencies.
- Use `sqflite_common_ffi` with in-memory database for storage integration tests.
- Widget tests use `pumpWidget` with `ProviderScope(overrides: [...])`.
- Group related tests with `group()`.
- Name test files `*_test.dart` in the matching directory structure.

### What to Test

- **Domain**: All state transitions, sealed class exhaustiveness, interface contracts.
- **Data**: Service implementations with mocked platform packages (AudioRecorder, Groq HTTP client).
- **Controllers**: State machine transitions with mocked services.
- **Widgets**: Button states, navigation triggers, conditional rendering, error states.
- **Storage**: CRUD operations, sync queue state machine, pagination, cascade deletes.
- **Network**: Response classification (2xx/4xx/5xx), timeout handling, retry logic.

### What NOT to Test

- Flutter framework internals (MaterialApp renders, Navigator works).
- Trivial getters on model classes.
- Platform behavior that can only be verified on a physical device (mark those
  acceptance criteria as requiring manual verification and cover them in a
  manual test plan — see below).

---

## Manual Test Plans

Physical devices are the only verifier for audio and notification contracts.
When a change ships contracts that can only be verified on a physical
device — push/local notification delivery, BGTask / WorkManager scheduling,
permission prompts, deep-link routing, audio session ownership, OEM-specific
Android behavior, hardware media buttons — write a **manual test plan**
that captures the verification cold so anyone can run it without archaeology.

**Location and naming**

- One file per work slice that needs device verification.
- Path: `docs/manual-tests/<slug>.md`. Existing plans are named after the
  design doc that introduced them (`p{NNN}-{short-description}.md`); name new
  plans after the issue or feature slice.
- Reference the plan from the PR that ships the change. Work whose device-only
  contracts are unverified stays marked "device verification pending" until
  every must-pass case in its plan is `passed`.

**Required structure**

Mirror the existing templates ([`p040-agenda-notifications.md`](docs/manual-tests/p040-agenda-notifications.md),
[`p039-t5b-handsfree-telemetry.md`](docs/manual-tests/p039-t5b-handsfree-telemetry.md))
so readers can pick up any plan without re-learning the format.

1. **Header block** — link to the design doc or issue, **Overall status**
   (`pending` / `in-progress` / `passed` / `failed`), "Why now", time budget,
   "What we are testing".
2. **Status legend** — define the per-step status vocabulary (see below).
   Newer plans link to the canonical legend in `p040-agenda-notifications.md`
   rather than copying it.
3. **Status summary table** — one row per case, current status.
4. **Setup section** — `S1`, `S2`, … numbered prerequisites (backend state,
   install command, inspector tools). Each gets its own `**Status:**`.
5. **Test cases** — `T1`, `T2`, … each with:
   - **Status:** marker (see legend).
   - **Do:** numbered steps the runner executes verbatim.
   - **Why:** which contract (ADR, design doc, or issue) this case actually
     verifies. Without this, future readers will skip the case without
     realising what they're skipping.
   - **Expected:** the concrete observable outcome. Reference specific
     log lines, OS UI elements, or `pendingNotificationRequests()` counts —
     not vague "should work".
   - **On failure:** the most likely root cause(s) and where to look first.
     This is the diff between a usable runbook and a re-read of the source.
6. **"When this plan is done" closing section** — clarify which cases are
   must-pass (any failure blocks shipping) vs OEM-conditional (failures
   acceptable when scoped to a documented device limitation).

**Per-case status vocabulary**

- `pending` — not yet attempted.
- `in-progress` — execution started, not yet decided.
- `passed (YYYY-MM-DD, <device + OS>)` — verified green; record the device
  (e.g. `iPhone 12 Pro, iOS 18.3`) so future runs know the coverage baseline.
- `failed (YYYY-MM-DD, <device + OS>): <one-line reason>` — verified red.
  File a GitHub issue and reference both the case and this file.
- `skipped (<reason>)` — case not applicable on the device (Android-only on
  iPhone) or deliberately deferred (real-device stretch after Simulator pass).

Update statuses **in-place during execution** and commit when the plan is
fully run. Avoid re-running silently — the on-disk record is the source of
truth for whether a contract has been verified.

**When the verification disclaimer can be dropped**

Work marked "Implemented (manual device verification pending)" becomes fully
verified once every must-pass case in its manual plan is `passed`.
OEM-conditional failures get documented as known limitations rather than
re-opening the work.

**When NOT to write a manual test plan**

- Unit-testable contracts (covered by `make test`).
- Behavior-preserving refactors (no new device contract introduced).
- Docs / config / build changes that don't touch runtime behavior.

If a device-adjacent change has *zero* device-only contracts, say so
explicitly in the PR rather than leaving the reader wondering whether the
plan was forgotten.

---

## Versioning & Releases

The app is versioned with [Semantic Versioning](https://semver.org) plus a
build number. **`pubspec.yaml`'s `version:` line is the single source of
truth** — nothing else stores the version. Managed versioning started at
**`v1.1.0`** (2026-06-22); the earlier `v0.1` tag predates this policy and is
kept only as history.

### Format

```
version: MAJOR.MINOR.PATCH+BUILD     # e.g. 1.1.0+2
```

- **MAJOR** — incompatible change to how the user works with the app, a data
  migration with reset risk, or a personal-agent API contract the old app can
  no longer talk to.
- **MINOR** — a new user-facing feature or capability, backward-compatible
  (e.g. "open the source conversation from a pin").
- **PATCH** — a bug fix or behavior correction with no new capability.
- **BUILD** (the `+N` suffix) — a monotonically increasing integer. iOS and
  Android **require** the build number to increase for every artifact installed
  on a device; it **never decreases**. Bump it on *every* version change, and
  again whenever you cut a fresh device build of an unchanged version.

When in doubt between two levels, pick the higher one.

### When to bump

Bump the version **in the same PR as the change**, as part of the diff — not in
a separate follow-up. Reviewers see the version move with the behavior it
describes.

- Feature PR → bump MINOR, reset PATCH to 0, BUILD +1 (`1.1.0+2` → `1.2.0+3`).
- Fix PR → bump PATCH, BUILD +1 (`1.2.0+3` → `1.2.1+4`).
- Docs / tests / CI / refactor with no shipped behavior change → no version
  bump (the BUILD number only needs to move when you actually build for a
  device).

The BUILD number is global and append-only: always the previous build + 1,
regardless of which of MAJOR/MINOR/PATCH moved.

### Tagging a release

After a version-bearing PR merges to `main`, tag the merge commit with an
annotated `vMAJOR.MINOR.PATCH` tag and push it. The tag is the canonical
"this version shipped here" marker; its annotation message is the release note.

```bash
git checkout main && git pull --ff-only
make tag                      # version from pubspec.yaml, note from the merge commit's subject
make tag MSG="v1.1.0 — open the source conversation from a pin"   # own note
```

`make tag` refuses when `HEAD` is not `origin/main` and does nothing when the
version is already tagged.

One tag per `MAJOR.MINOR.PATCH`; the BUILD number is not tagged. If several
device builds share a version, only the version is tagged.

### Versions vs. design docs

Design-doc numbers (`Pnnn`, `0nn`, from the deleted proposal library)
track *design*; the version tracks the *shipped app*. They are not 1:1 — a
single release may land several design slices, and one design may ship across
several releases. Reference the design doc or issue in the commit/PR;
reference the version in the tag.

### Building a release

`make install-ios` (stable flavor, release) builds whatever `pubspec.yaml`
currently declares and installs it on the connected device. Bump the version
*before* building so the installed artifact carries the right number.

### Android build (laptop.lan)

Android is built on the workspace host (laptop.lan), not on the Mac; the Mac
builds only iOS. Toolchain: Flutter in `~/development/flutter` (3.47.x),
OpenJDK 21 **JDK** (`openjdk-21-jdk-headless` — a JRE alone fails with
"does not provide the required capabilities: [JAVA_COMPILER]"), Android SDK in
`~/Android/Sdk` (`ANDROID_HOME`). SDK licences need no `sdkmanager --licenses`
with the current Android CLI; Gradle downloads missing platforms itself.

- `make install-android` / `make install-android-dev` build the release APK of
  the flavour for arm64 only (the Pixel; `ANDROID_TARGET=` overrides, e.g.
  `android-arm,android-arm64,android-x64` for a universal APK) and install it
  over adb; exactly one Android device must be connected (USB debugging or
  wireless debugging). Over USB, `adb devices` shows "no permissions" until the udev rules are installed
  (`sudo apt install android-sdk-platform-tools-common`, then replug).
- The Silero VAD model is not in git: `make vad-model` (a prerequisite of both
  targets) fetches it; copy `.env.mobile` into a new worktree by hand.
- After changing the JDK run `./gradlew --stop` in `android/`: a running
  Gradle daemon keeps the old toolchain probe.
- `flutter_local_notifications` needs core library desugaring
  (`android/app/build.gradle.kts`); do not remove it.

---

## Coding Conventions

### Feature Implementation Order

Before changing an area, read the existing code (and any related design docs
at the tag `pre-base-cut`). Understand patterns before changing
them. Then build in this order:

1. Start with domain types/interfaces if they don't exist yet.
2. Write the data implementation that implements the interface.
3. Write the controller (StateNotifier) that orchestrates the domain logic.
4. Write the screen (ConsumerWidget/ConsumerStatefulWidget) that renders state.
5. Add Riverpod providers and register routes in `router.dart`.

### State Management

All state is managed via Riverpod:

```dart
// Controllers use StateNotifier:
class RecordingController extends StateNotifier<RecordingState> {
  RecordingController(this._recordingService) : super(const RecordingState.idle());
  final RecordingService _recordingService;
}

// Providers are declared per-feature:
final recordingControllerProvider =
    StateNotifierProvider<RecordingController, RecordingState>((ref) {
  return RecordingController(ref.watch(recordingServiceProvider));
});
```

- Use `StateNotifierProvider` for mutable state with business logic.
- Use `Provider` for injecting services and configuration.
- Use `FutureProvider` for async one-shot data loading.
- Use `FutureProvider.family` when the query needs a parameter.
- **Never use global singletons.** All dependencies flow through Riverpod.

### Navigation

All navigation uses GoRouter:

- Routes are defined in `lib/app/router.dart`.
- The shell uses `StatefulShellRoute.indexedStack` with 5 tabs (Dziś, Agenda, Sprawy, Zakupy, Rozmowy; ADR-ARCH-013); the app opens on Dziś and Back on a tab goes there. Record is outside the shell, reached from Settings; the mic lives in the conversation field. Routines are managed in a folded section of the Agenda (ADR-ARCH-012).
- Child routes (e.g., `/agenda/routines/:id`) stay within their branch.
- Navigation arguments pass via GoRouter `extra` parameter.
- P020 established the 5-branch route structure. Feature work (P021–P024)
  **replaced placeholder screens** in existing routes — new features do not
  add new top-level routes.
- The top bar of a tab: its title, the tab's own actions, then `AppBarActions`
  (`core/widgets/`), the same icons on every tab: Miejsca, Pins, Settings
  (Settings at the right edge); no overflow menu. Since ADR-ARCH-013: Jedzenie, Pinezki, Miejsca, Ustawienia.
- Infrequently accessed screens (e.g., Settings) are top-level GoRoutes outside
  the shell. Navigate to them with `context.push()` (not `context.go()`) to
  preserve shell state.

### Error Handling

```dart
// Always catch and handle — never silently swallow:
try {
  await service.doSomething();
} catch (e) {
  state = RecordingState.error('Failed to start recording: $e');
}

// Use typed exceptions for domain-level errors:
class SttException implements Exception {
  final String message;
  SttException(this.message);
}

// Show errors to the user via state, not raw exceptions:
// Controller catches → updates state → UI renders error state
```

### Naming

| Element | Convention | Example |
|---------|-----------|---------|
| Services (abstract) | domain concept | `RecordingService`, `SttService`, `StorageService` |
| Services (impl) | abstract name + Impl | `RecordingServiceImpl`, `GroqSttService` |
| Controllers | feature + Controller | `RecordingController`, `HistoryNotifier` |
| Providers | camelCase + Provider | `recordingServiceProvider`, `appSettingsProvider` |
| Screens | feature + Screen | `RecordingScreen`, `TranscriptReviewScreen` |
| States (sealed) | feature + State | `RecordingState.idle()`, `RecordingState.recording()` |
| Models | noun | `Transcript`, `SyncQueueItem`, `AppSettings` |
| Enums | noun | `SyncStatus`, `DisplaySyncStatus`, `ConnectivityStatus` |

### File Organization

- One major class per file (screen, controller, service, model).
- File name matches class name in snake_case: `RecordingScreen` → `recording_screen.dart`.
- Don't create `utils.dart` or `helpers.dart` — put functions near their callers.
- Don't create `constants.dart` — put constants with the types they relate to.
- Feature directory structure: `data/`, `domain/`, `presentation/`.

### Commit Messages

Use conventional commits:

```
feat(recording): add RecordingService with 16kHz WAV capture

Implements the RecordingService interface and RecordingServiceImpl
using the record package. Configures AudioEncoder.wav at 16kHz mono.
```

Format: `type(scope): description`

Types: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, `ci`
Scope: feature or layer name (e.g., `recording`, `core/storage`, `app`)

### Tool Gotcha: Avoid Heredocs in gh/git Commands

**Never use heredocs (`<<EOF`, `<<'EOF'`) in `gh` or `git` commands.**
They cause quoting issues, break in some shells, and are hard to debug.
Instead, use the `--body-file` / `-F` flag with a temp file, or pass short
strings directly with `--body "..."` / `-m "..."`.

```bash
# BAD — heredoc
gh pr create --body "$(cat <<'EOF'
...
EOF
)"

# GOOD — temp file
echo "PR body here" > /tmp/pr-body.md
gh pr create --body-file /tmp/pr-body.md

# GOOD — short inline string
gh pr create --body "Summary of changes"
```

---

## Cross-Feature Contracts

These are the key integration points between features. The numbers cite the
design history at the tag `pre-base-cut`. When modifying code near
these boundaries, verify both sides match.

### Audio Format Contract (001 → 002)

Design 001 produces WAV files. Design 002 consumes them.

| Setting | Value | Owner |
|---------|-------|-------|
| Sample rate | 16 kHz | 001 |
| Channels | Mono | 001 |
| Encoding | PCM 16-bit | 001 |
| Format | WAV (`AudioEncoder.wav`) | 001 |
| Validation | Rejects non-16kHz input | 002 |

### TranscriptResult Contract (002 → 003)

```
TranscriptResult {
  text: String
  segments: List<TranscriptSegment>
  detectedLanguage: String       // ISO 639-1
  audioDurationMs: int
}
```

Passed via GoRouter `extra` to `/record/review`.

### StorageService Contract (004 → 003, 005, 007, 018)

```
StorageService {
  saveTranscript(Transcript)
  getTranscript(String id) → Transcript?
  getTranscripts({limit, offset}) → List<Transcript>
  deleteTranscript(String id)
  enqueue(String transcriptId)
  getPendingItems() → List<SyncQueueItem>
  markSending(String id)
  markSent(String id)            // DELETES the sync_queue row
  markFailed(String id, String error, {int? overrideAttempts})  // P018-T2
  markPendingForRetry(String id) // clears error_message (P018-T2)
  getFailedItems({int? maxAttempts}) → List<SyncQueueItem>      // P018-T2
  getDeviceId() → String
  recoverStaleSending() → int   // P018-T1: resets sending→pending
}
```

### Sync Queue State Machine (004, 005)

```
[pending] → [sending] → (row deleted via markSent)
                ↓
            [failed] → [pending] (via markPendingForRetry after backoff)
```

- `sent` is NOT a persisted state — sent rows are deleted.
- History (007) derives "sent" from absence of a sync_queue row.
- `SyncStatus` enum: `{ pending, sending, failed }` (no `sent`).
- `DisplaySyncStatus` enum (view-level, 007 only): `{ sent, pending, failed }`.

### Route Ownership (008, 020 → 001, 006, 007, 021–024)

P020 restructured the shell to 5 branches. Feature work replaces placeholder
screens within this structure — it does not add routes.

| Route | Owner | Content owner |
|-------|-------|---------------|
| `/today` | ADR-ARCH-013 (shell branch 0) | TodayScreen (Dziś), with the ConversationField |
| `/agenda` | 020 (shell branch 1) | 021 (AgendaScreen), with RoutinesSection at its end (ADR-ARCH-012) |
| `/shopping` | 020 (shell branch 3) | voice-agent#371 (replaced Plan) |
| `/record` | ADR-ARCH-013 (outside shell, from Settings) | 001 (RecordingScreen), diagnostics |
| `/record/history` | 020 (child of /record) | 007 (HistoryScreen) |
| `/record/history/:id` | 020 (child of /record/history) | 007 (TranscriptDetailScreen) |
| `/agenda/routines/new` | ADR-ARCH-012 (child of /agenda) | RoutineFormScreen |
| `/agenda/routines/:id` | ADR-ARCH-012 (child of /agenda) | RoutineDetailScreen; `edit` child: RoutineFormScreen |
| `/routines`, `/routines/:id` | ADR-ARCH-012 (outside shell) | redirects to `/agenda` and `/agenda/routines/:id` |
| `/chat` | 020 (shell branch 4) | 024 (ChatPlaceholderScreen → real screen) |
| `/places` | outside shell | places (PlacesScreen) — an icon in the bar of every tab (`AppBarActions`) |
| `/matters` | ADR-ARCH-012 (shell branch 2 since ADR-ARCH-013) | MattersScreen, the "Sprawy" tab |
| `/matters/new` | R3 matters (child of /matters) | MatterFormScreen — pops with the saved MatterDetail |
| `/matters/:id` | R3 matters (child of /matters) | MatterDetailScreen |
| `/routine/:id`, `/matter/:id` | ADR-ARCH-013 (outside shell) | RoutineDetailScreen, MatterDetailScreen, opened over Dziś; `/routine/:id/edit`: RoutineFormScreen (a detail page pushes the form under its own route, never across the shell) |
| `/diet`, `/diet/menu`, `/diet/own-meals`, `/diet/target` | ADR-ARCH-013 (outside shell) | the diet's screens (DietDayScreen with the field, MenuScreen, OwnMealsScreen, TargetScreen) |
| `/diet/own-meals/:id` | assignment 2026-12-08-va-recipes (child of /diet/own-meals) | RecipeScreen — `extra`: the DietOwnMeal of the row, shown while the page reads it again |
| `/money`, `/money/new`, `/money/:id` | assignment 2027-01-01-va-parity (outside shell) | MoneyScreen (movements to settle), MovementScreen (one typed by hand, one to settle); opened from the "Finanse" line on Dziś |
| `/pins` | 045 (outside shell) | 045 (PinsScreen) — an icon in the bar of every tab (`AppBarActions`) |
| `/pins/new` | voice-agent#386 (child of /pins) | voice-agent#386 (PinFormScreen) — `extra`: starting text |
| `/pins/:id` | 045 (child of /pins) | 045 (PinDetailScreen) |
| `/pins/:id/edit` | voice-agent#386 (child of /pins/:id) | voice-agent#386 (PinFormScreen) — `extra`: the PinDetail |
| `/settings` | 020 (outside shell) | 006 (SettingsScreen) |
| `/settings/advanced` | 020 (child of /settings) | 013 (AdvancedSettingsScreen) |

### Stub Provider Pattern (005, 008 → 006)

Two design slices defined stub providers that 006 replaced:

| Stub | Defined by | Returns | Replaced by 006 with |
|------|-----------|---------|---------------------|
| `apiConfigProvider` | 005 | `ApiConfig(url: null)` | Real provider reading from `appSettingsProvider` |
| `apiUrlConfiguredProvider` | 008 | `false` | Real provider checking if URL is set |

---

## Quick Reference

```bash
# Makefile targets (preferred)
make setup                   # Full setup: flutter pub get + download Silero VAD model
make deps                    # Flutter pub get only
make vad-model               # Download Silero VAD v5 ONNX model (~2 MB)
make verify-changed          # Dev loop: analyze + tests of the touched modules
make verify                  # Run analyze + the full suite (before PR ready / push)
make analyze                 # Static analysis only
make test                    # Run tests only
make test-times              # Full suite + the slowest test files
make tag                     # Tag main's HEAD with pubspec.yaml's version, push the tag
make clean                   # Remove build artifacts and downloaded models
make install-android-dev     # Build + install dev (release) on the connected Android device

# Direct Flutter commands
flutter analyze              # Static analysis — zero issues required
flutter test                 # Run all tests
flutter test --coverage      # With coverage report
flutter test test/features/agenda   # One module's tests
flutter build apk --debug    # Android debug build
flutter build ios --debug --no-codesign  # iOS debug build
```
