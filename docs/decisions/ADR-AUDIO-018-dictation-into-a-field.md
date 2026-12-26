# ADR-AUDIO-018: Dictation into a field takes push-to-talk's path and is not an utterance

Status: Accepted
Decided in: assignment `2026-12-26-p2-progress-apps` of the workspace (exploration `2026-12/14-recent-activity`)
Adds to: [ADR-AUDIO-005](./ADR-AUDIO-005-microphone-exclusivity-file-ownership.md), [ADR-AUDIO-013](./ADR-AUDIO-013-android-three-microphone-modes.md), [ADR-AUDIO-014](./ADR-AUDIO-014-android-own-transient-audio-focus.md)

## Context

"Co się ruszyło?" asks for one sentence on a commitment, a matter and a triage, and the owner wants
to say it. Until now everything recorded was an utterance: saved as a transcript, queued and answered
by personal-agent. A sentence for a field must not start a turn, and the microphone has one owner.

## Decision

1. **Push-to-talk's path.** A dictation is a recording of `RecordingController`: a reply being spoken
   stops, listening pauses for the recording's length (`suspendForManualRecording`) and comes back
   when it ends, the app holds its transient focus, the transcription is the same.
2. **The words go to the field.** The controller remembers for whom it records (`startDictation`).
   Then `stopAndTranscribe` hands the words over and saves no transcript and queues nothing, whoever
   ended the recording: the field's button or anything else that calls it.
3. **Nothing is sent by itself.** The words land in the text field, after what is there; the owner
   reads them, corrects them and saves.
4. **Leaving the field gives the dictation up** (`endDictation`): a recording is dropped, words still
   being transcribed are not kept, an error is not left for the next screen. The app going to the
   background drops it, as it drops push-to-talk (ADR-PLATFORM-002).
5. **One button, bound by the app.** The recording feature owns `DictationButton`; core has the
   provider `dictationButtonProvider`, null by default, so any field can offer speech without
   importing the feature.

## Consequences

- A dictation leaves no transcript in History; a sentence lost with its sheet is said again.
- While a dictation runs, listening hears nothing; it comes back once the words are in the field,
  also with the sheet still open.
- The headset's button pauses and resumes a dictation, as it does push-to-talk.
- Device plan: [dictation-into-a-field.md](../manual-tests/dictation-into-a-field.md).
