import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:voice_agent/core/audio/audio_feedback_provider.dart';
import 'package:voice_agent/core/audio/audio_feedback_service.dart';
import 'package:voice_agent/core/background/background_service_provider.dart';
import 'package:voice_agent/core/config/app_config.dart';
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:voice_agent/core/config/app_config_service.dart';
import 'package:voice_agent/core/media_button/media_button_provider.dart';
import 'package:voice_agent/core/storage/storage_provider.dart';
import 'package:voice_agent/core/tts/tts_provider.dart';
import 'package:voice_agent/core/tts/tts_service.dart';
import 'package:voice_agent/features/recording/domain/recording_state.dart';
import 'package:voice_agent/features/recording/domain/stt_exception.dart';
import 'package:voice_agent/features/recording/presentation/dictation_button.dart';
import 'package:voice_agent/features/recording/presentation/recording_providers.dart';

import '../../../helpers/stub_background_service.dart';
import '../../../helpers/stub_media_button.dart';
import '../../../helpers/stub_session_control.dart';
import 'recording_controller_test.dart'
    show FakeRecordingService, FakeStorageService, FakeSttService;

class _Config extends AppConfigService {
  @override
  Future<AppConfig> load() async => const AppConfig(
        groqApiKey: 'key',
        apiUrl: 'https://test.example.com/api',
      );
}

class _Sounds implements AudioFeedbackService {
  @override
  Future<void> startProcessingFeedback() async {}
  @override
  Future<void> stopLoop() async {}
  @override
  Future<void> playSuccess() async {}
  @override
  Future<void> playError() async {}
  @override
  void dispose() {}
}

class _Tts implements TtsService {
  int stops = 0;
  @override
  ValueListenable<bool> get isSpeaking => ValueNotifier(false);
  @override
  Future<void> speak(String text, {String? languageCode}) async {}
  @override
  Future<void> stop() async => stops++;
  @override
  void dispose() {}
}

void main() {
  late FakeRecordingService mic;
  late FakeSttService stt;
  late FakeStorageService storage;
  late _Tts tts;
  late List<String> heard;

  Future<ProviderContainer> pump(WidgetTester t, {bool start = false}) async {
    SharedPreferences.setMockInitialValues({});
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
    mic = FakeRecordingService();
    stt = FakeSttService();
    storage = FakeStorageService();
    tts = _Tts();
    heard = [];
    final c = ProviderContainer(overrides: [
      appConfigServiceProvider.overrideWithValue(_Config()),
      recordingServiceProvider.overrideWithValue(mic),
      sttServiceProvider.overrideWithValue(stt),
      storageServiceProvider.overrideWithValue(storage),
      ttsServiceProvider.overrideWithValue(tts),
      audioFeedbackServiceProvider.overrideWithValue(_Sounds()),
      backgroundServiceProvider.overrideWithValue(StubBackgroundService()),
      mediaButtonProvider.overrideWithValue(StubMediaButtonPort()),
      ...sessionControlTestOverrides,
    ]);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(body: DictationButton(onText: heard.add, start: start)),
      ),
    ));
    await t.pump();
    await t.pump();
    return c;
  }

  testWidgets('a tap records, the next one gives the words', (t) async {
    await pump(t);
    await t.tap(find.byKey(const Key('dictation-start')));
    await t.pumpAndSettle();
    expect(tts.stops, 1, reason: 'a reply being spoken stops');
    expect(find.text('Gotowe · 0:00'), findsOneWidget);
    await t.tap(find.byKey(const Key('dictation-stop')));
    await t.pumpAndSettle();
    expect(heard, ['Hello world']);
    expect(storage.enqueuedIds, isEmpty);
    expect(find.byKey(const Key('dictation-start')), findsOneWidget);
  });

  testWidgets('opened by the microphone it records at once; leaving drops it',
      (t) async {
    final c = await pump(t, start: true);
    await t.pumpAndSettle();
    expect(mic.isRecording, isTrue);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const SizedBox(),
    ));
    await t.pumpAndSettle();
    expect(mic.isRecording, isFalse);
    expect(c.read(recordingControllerProvider), isA<RecordingIdle>());
    expect(heard, isEmpty);
  });

  testWidgets('a failure is said under the button and can be tried again',
      (t) async {
    await pump(t);
    stt.throwSttException = const SttException('Brak sieci');
    await t.tap(find.byKey(const Key('dictation-start')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dictation-stop')));
    await t.pumpAndSettle();
    expect(find.text('Brak sieci'), findsOneWidget);
    stt.throwSttException = null;
    await t.tap(find.byKey(const Key('dictation-start')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dictation-stop')));
    await t.pumpAndSettle();
    expect(heard, ['Hello world']);
  });

  testWidgets('a second try never passes idle, which would give the '
      'microphone back to listening', (t) async {
    final c = await pump(t);
    stt.throwSttException = const SttException('Brak sieci');
    await t.tap(find.byKey(const Key('dictation-start')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('dictation-stop')));
    await t.pumpAndSettle();
    final states = <RecordingState>[];
    c.listen(recordingControllerProvider, (_, s) => states.add(s));
    await t.tap(find.byKey(const Key('dictation-start')));
    await t.pumpAndSettle();
    expect(states.map((s) => s.runtimeType), [RecordingActive]);
  });

  testWidgets('a second tap on Gotowe does not transcribe twice', (t) async {
    final c = await pump(t);
    await t.tap(find.byKey(const Key('dictation-start')));
    await t.pumpAndSettle();
    final controller = c.read(recordingControllerProvider.notifier);
    final both = [controller.stopAndTranscribe(), controller.stopAndTranscribe()];
    await t.pumpAndSettle();
    await Future.wait(both);
    expect(heard, ['Hello world']);
  });
}
