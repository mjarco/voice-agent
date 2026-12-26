import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:voice_agent/core/providers/agent_reply_provider.dart';
import 'package:voice_agent/core/theme/app_colors.dart';
import 'package:voice_agent/core/tts/tts_provider.dart';
import 'package:voice_agent/features/recording/domain/hands_free_session_state.dart';
import 'package:voice_agent/features/recording/domain/recording_state.dart';
import 'package:voice_agent/features/recording/presentation/recording_providers.dart';

/// Speech into a text field (ADR-AUDIO-018): a tap records, the next one
/// writes the words into the field through [onText]. The recording takes the
/// microphone as push-to-talk does, so listening pauses for its length, and
/// it is never an utterance to personal-agent. Leaving the field drops it.
class DictationButton extends ConsumerStatefulWidget {
  const DictationButton({
    super.key,
    required this.onText,
    this.start = false,
    this.onBusy,
  });

  final ValueChanged<String> onText;

  /// Told when words are on their way (recording or being written), so the
  /// form is not sent without them, and when they are not any more.
  final ValueChanged<bool>? onBusy;

  /// Record at once: the field was opened by its microphone.
  final bool start;

  @override
  ConsumerState<DictationButton> createState() => _DictationButtonState();
}

class _DictationButtonState extends ConsumerState<DictationButton> {
  late final _controller = ref.read(recordingControllerProvider.notifier);

  /// Set once this field has recorded; the errors before it are not its own.
  bool _used = false;
  bool _starting = false;
  bool _told = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.start) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_start());
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    if (_used) {
      final controller = _controller;
      // After the frame: a provider may not change while the tree does.
      Future.microtask(() => controller.endDictation(_onText));
    }
    super.dispose();
  }

  /// One object for the length of the field: the controller knows it by
  /// identity.
  late final void Function(String) _onText = _deliver;

  void _deliver(String text) {
    if (mounted) widget.onText(text);
  }

  void _tell() {
    final s = ref.read(recordingControllerProvider);
    final busy =
        _starting ||
        (_used &&
            (s is RecordingActive ||
                s is RecordingPaused ||
                s is RecordingTranscribing));
    if (busy == _told) return;
    _told = busy;
    widget.onBusy?.call(busy);
  }

  Future<void> _start() async {
    final hfState = ref.read(handsFreeControllerProvider);
    final rec = ref.read(recordingControllerProvider);
    if (_starting ||
        rec is RecordingActive ||
        rec is RecordingPaused ||
        rec is RecordingTranscribing ||
        (hfState is HandsFreeListening &&
            hfState.phase == HandsFreeListeningPhase.stopping)) {
      return;
    }
    final controller = _controller;
    setState(() => _starting = true);
    _tell();
    // The steps of push-to-talk: the reply stops, listening pauses.
    ref.read(latestAgentReplyProvider.notifier).state = null;
    final handsFree = ref.read(handsFreeControllerProvider.notifier);
    await ref.read(ttsServiceProvider).stop();
    if (!mounted) return;
    await handsFree.suspendForManualRecording();
    if (!mounted) {
      await handsFree.resumeAfterManualRecording();
      return;
    }
    _used = true;
    await controller.startDictation(_onText);
    if (!mounted) return;
    setState(() => _starting = false);
    _tell();
  }

  Future<void> _stop() => _controller.stopAndTranscribe();

  @override
  Widget build(BuildContext context) {
    ref.listen(recordingControllerProvider, (_, _) => _tell());
    final state = ref.watch(recordingControllerProvider);
    final colors = AppColors.of(context);
    final recording = state is RecordingActive || state is RecordingPaused;
    if (recording && _used) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
    if (_used && state is RecordingTranscribing) {
      return const Row(
        key: Key('dictation-busy'),
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Flexible(child: Text('Zapisuję słowa…')),
        ],
      );
    }
    if (_used && recording) {
      final s = _controller.currentElapsed.inSeconds;
      return TextButton.icon(
        key: const Key('dictation-stop'),
        onPressed: _stop,
        style: TextButton.styleFrom(foregroundColor: colors.micRecording),
        icon: const Icon(Icons.stop_circle),
        label: Text('Gotowe · ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}'),
      );
    }
    final error = _used && !_starting && state is RecordingError ? state.message : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          key: const Key('dictation-start'),
          onPressed: _starting ? null : _start,
          icon: const Icon(Icons.mic),
          label: const Text('Powiedz'),
        ),
        if (error != null)
          Text(
            error,
            key: const Key('dictation-error'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
