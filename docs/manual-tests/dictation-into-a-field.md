# Manual test plan: dictation into "Co się ruszyło?" (ADR-AUDIO-018)

**Design:** [ADR-AUDIO-018](../decisions/ADR-AUDIO-018-dictation-into-a-field.md); workspace assignment `2026-12-26-p2-progress-apps`.
**Overall status:** passed
**Why now:** a recording that is not an utterance is new; only a device has the microphone, its focus and the listening session.
**Time budget:** 10 minutes.
**What we are testing:** speech lands in the field and nowhere else, and the microphone goes back to whoever had it.

Status legend: as in [p040-agenda-notifications.md](p040-agenda-notifications.md).

| Case | Status |
|---|---|
| S1 Dev build and a test personal-agent | passed (2026-12-26, Pixel, Android, build 0167430) |
| T1 A sentence said on a commitment | passed (2026-12-26, Pixel, Android, build 0167430) |
| T2 Leaving the sheet while recording | passed (2026-12-26, Pixel, Android, build 0167430) |
| T3 Listening is on | passed (2026-12-26, Pixel, Android, build 0167430) |
| T4 The app sent to the background | passed (2026-12-26, Pixel, Android, build 0167430) |

## Setup

- **S1** The dev flavour of this branch on the Pixel, pointed at a personal-agent with ADR-CORE-152 that is not production; a Groq key in Settings. **Status:** passed (2026-12-26, Pixel, Android, build 0167430)

## Test cases

### T1 A sentence said on a commitment

**Status:** passed (2026-12-26, Pixel, Android, build 0167430)

**Do:**
1. Open a commitment, tap the microphone in "Co się ruszyło?".
2. Say a sentence, tap "Gotowe".
3. Read the text, tap "Zapisz".

**Why:** decisions 2 and 3.

**Expected:** the sheet opens recording; the words appear in the field; after Zapisz the sentence stands under the field and Dziś shows the green line. Rozmowy has no new conversation and History no new transcript.

**On failure:** a new conversation: the controller lost for whom it records; look at what cleared `_dictation` before `stopAndTranscribe`.

### T2 Leaving the sheet while recording

**Status:** passed (2026-12-26, Pixel, Android, build 0167430)

**Do:** open the sheet by the microphone, say a few words, swipe the sheet down.

**Why:** decision 4.

**Expected:** Android's microphone indicator goes out within a second; nothing is saved or sent.

**On failure:** `endDictation` did not run: look at `DictationButton.dispose`.

### T3 Listening is on

**Status:** passed (2026-12-26, Pixel, Android, build 0167430)

**Do:** switch listening on in the conversation field, then do T1.

**Why:** decision 1.

**Expected:** the sentence reaches only the field; listening comes back after "Gotowe", and an utterance said then goes to personal-agent as usual.

**On failure:** listening stays paused: `VoiceInputsHost` did not see the recording go idle.

### T4 The app sent to the background

**Status:** passed (2026-12-26, Pixel, Android, build 0167430)

**Do:** while the sheet records, press Home; come back.

**Why:** decision 4.

**Expected:** the sheet offers "Powiedz" again; no words, nothing sent.

**On failure:** look at `didChangeAppLifecycleState`.

## When this plan is done

T1, T2 and T3 must pass. T4 may be skipped when the shared cancel-on-background case of push-to-talk has passed on the same build.
