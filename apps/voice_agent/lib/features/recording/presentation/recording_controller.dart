import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:voice_agent/core/audio/audio_feedback_provider.dart';
import 'package:voice_agent/core/audio_focus/audio_focus_provider.dart';
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:pa_core/core/models/transcript.dart';
import 'package:voice_agent/core/storage/storage_provider.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:voice_agent/features/recording/domain/recording_result.dart';
import 'package:voice_agent/features/recording/domain/recording_service.dart';
import 'package:voice_agent/features/recording/domain/recording_state.dart';
import 'package:voice_agent/features/recording/domain/stt_exception.dart';
import 'package:voice_agent/features/recording/domain/stt_service.dart';

class RecordingController extends StateNotifier<RecordingState>
    with WidgetsBindingObserver {
  RecordingController(this._service, this._sttService, this._ref)
      : super(const RecordingState.idle()) {
    WidgetsBinding.instance.addObserver(this);
  }

  final RecordingService _service;
  final SttService _sttService;
  final Ref _ref;
  StreamSubscription<Duration>? _elapsedSub;
  Duration _currentElapsed = Duration.zero;

  /// Where the words of a recording dictated into a field go (ADR-AUDIO-018);
  /// null when the recording is an utterance to personal-agent.
  void Function(String text)? _dictation;
  bool _startingDictation = false;

  /// The recorder is being stopped: a second tap does not transcribe twice.
  bool _stopping = false;

  /// Records into a field: the words go to [onText], not to personal-agent.
  /// However the recording ends (the field's button, the headset), they stay
  /// the field's; [endDictation] gives it up.
  Future<void> startDictation(void Function(String text) onText) async {
    // A second try starts from the error itself: idle on the way would give
    // the microphone back to listening beside this recording.
    if (_startingDictation ||
        (state is! RecordingIdle && state is! RecordingError)) {
      return;
    }
    _dictation = onText;
    _startingDictation = true;
    try {
      await startRecording();
    } finally {
      _startingDictation = false;
    }
    if (!mounted) return;
    if (identical(_dictation, onText)) {
      if (state is! RecordingActive) _dictation = null;
      return;
    }
    // Given up while the microphone was starting.
    if (state is RecordingActive) {
      await cancelRecording();
    } else if (state is RecordingError) {
      state = const RecordingState.idle();
    }
  }

  /// The field of [onText] is gone: a recording is dropped, words still being
  /// transcribed are not kept, an error is not left for another screen.
  Future<void> endDictation(void Function(String text) onText) async {
    if (!mounted) return;
    if (identical(_dictation, onText)) {
      _dictation = null;
      // [startDictation] ends it once the microphone has started.
      if (_startingDictation) return;
      if (state is RecordingActive || state is RecordingPaused) {
        await cancelRecording();
      } else if (state is RecordingTranscribing) {
        state = const RecordingState.idle();
      }
    }
    if (mounted && state is RecordingError) {
      state = const RecordingState.idle();
    }
  }

  Duration get currentElapsed => _currentElapsed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused &&
        (this.state is RecordingActive || this.state is RecordingPaused)) {
      cancelRecording();
    }
  }

  Future<void> startRecording() async {
    final granted = await _service.requestPermission();
    if (!granted) {
      state = const RecordingState.error(
        'Microphone permission denied. Please enable it in app settings.',
        requiresSettings: true,
      );
      return;
    }

    // Await the initial config load so we read the persisted key, not the default null.
    await _ref.read(appConfigProvider.notifier).loadCompleted;
    final config = _ref.read(appConfigProvider);
    if (config.groqApiKey == null || config.groqApiKey!.isEmpty) {
      state = const RecordingState.error(
        'Groq API key not set.',
        requiresAppSettings: true,
      );
      return;
    }

    if (config.apiUrl == null || config.apiUrl!.isEmpty) {
      state = const RecordingState.error(
        'API URL not set.',
        requiresAppSettings: true,
      );
      return;
    }

    try {
      if (!await _sttService.isModelLoaded()) {
        await _sttService.loadModel();
      }

      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/recording_${DateTime.now().millisecondsSinceEpoch}.wav';

      _currentElapsed = Duration.zero;
      _elapsedSub = _service.elapsed.listen((d) {
        _currentElapsed = d;
      });

      // Push-to-talk holds the app's transient focus while the button is
      // held (ADR-AUDIO-014); a refusal does not stop an explicit press.
      await _ref.read(audioFocusProvider).request();
      await _service.start(outputPath: path);
      state = const RecordingState.recording();
    } catch (e) {
      unawaited(_ref.read(audioFocusProvider).abandon());
      _cleanupSubscription();
      state = RecordingState.error('Failed to start recording: $e');
    }
  }

  /// Stop recording, transcribe, save to storage, enqueue for sync, emit idle.
  /// If [silentOnEmpty] is true and the transcription result is empty,
  /// emits [RecordingIdle] without an error (used for press-and-hold).
  Future<void> stopAndTranscribe({bool silentOnEmpty = false}) async {
    if (_stopping) return;
    _stopping = true;
    // ADR-NET-008: the subject is the screen's at the release, before the
    // owner can leave it while the recording is transcribed.
    final subject = _ref.read(utteranceSubjectReaderProvider)().key;
    final dictation = _dictation;
    try {
      final RecordingResult recordingResult;
      try {
        recordingResult = await _service.stop();
      } finally {
        _stopping = false;
        // Given back even when the stop fails: an error state never
        // reaches the return to Listening that would ask for it again.
        unawaited(_ref.read(audioFocusProvider).abandon());
      }
      _cleanupSubscription();

      state = const RecordingState.transcribing();
      // A dictation has no reply to end this sound; its button shows it.
      if (dictation == null) {
        unawaited(_ref.read(audioFeedbackServiceProvider).startProcessingFeedback());
      }

      final transcriptResult = await _sttService.transcribe(
        recordingResult.filePath,
      );

      if (!mounted) return;

      if (dictation != null) {
        // Given up meanwhile: the state is no longer this recording's.
        if (!identical(_dictation, dictation)) return;
        _dictation = null;
        final said = transcriptResult.text.trim();
        if (said.isEmpty) {
          state = const RecordingState.error('Nic nie usłyszałem');
          return;
        }
        state = const RecordingState.idle();
        dictation(said);
        return;
      }

      if (transcriptResult.text.trim().isEmpty) {
        if (silentOnEmpty) {
          unawaited(_ref.read(audioFeedbackServiceProvider).stopLoop());
          state = const RecordingState.idle();
        } else {
          unawaited(_ref.read(audioFeedbackServiceProvider).playError());
          state = const RecordingState.error('Transcription returned empty text.');
        }
        return;
      }

      final storage = _ref.read(storageServiceProvider);
      final deviceId = await storage.getDeviceId();
      if (!mounted) return;

      final transcript = Transcript(
        id: const Uuid().v4(),
        text: transcriptResult.text.trim(),
        language: transcriptResult.detectedLanguage,
        audioDurationMs: transcriptResult.audioDurationMs,
        deviceId: deviceId,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        subject: subject,
      );

      await storage.saveTranscript(transcript);
      if (!mounted) return;

      try {
        await storage.enqueue(transcript.id);
        if (!mounted) return;
        // Loop continues — sync_worker will play success/error on API response.
        state = const RecordingState.idle();
      } catch (e) {
        // Rollback: remove the transcript so it doesn't orphan.
        unawaited(storage.deleteTranscript(transcript.id));
        if (!mounted) return;
        unawaited(_ref.read(audioFeedbackServiceProvider).playError());
        state = RecordingState.error('Failed to enqueue transcript: $e');
      }
    } catch (e) {
      if (dictation != null) {
        if (!mounted || !identical(_dictation, dictation)) return;
        _dictation = null;
      }
      _cleanupSubscription();
      unawaited(_ref.read(audioFeedbackServiceProvider).playError());
      if (e is SttException) {
        state = RecordingState.error(e.message);
      } else {
        state = RecordingState.error('Transcription failed: $e');
      }
    }
  }

  Future<void> pauseRecording() async {
    if (state is! RecordingActive) return;
    await _service.pause();
    state = const RecordingState.paused();
  }

  Future<void> resumeRecording() async {
    if (state is! RecordingPaused) return;
    await _service.resume();
    state = const RecordingState.recording();
  }

  Future<void> cancelRecording() async {
    _dictation = null;
    try {
      await _service.cancel();
    } catch (_) {
      // Best-effort cleanup
    }
    unawaited(_ref.read(audioFocusProvider).abandon());
    _cleanupSubscription();
    state = const RecordingState.idle();
  }

  void resetToIdle() {
    state = const RecordingState.idle();
  }

  void _cleanupSubscription() {
    _elapsedSub?.cancel();
    _elapsedSub = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cleanupSubscription();
    super.dispose();
  }
}
