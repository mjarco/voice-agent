// Shared boot used by both flavor entrypoints.
//
// `lib/main_dev.dart` wires `Telemetry.instance` to the OTel-backed
// implementation and then calls `appMain()`. `lib/main_stable.dart`
// (and the default `lib/main.dart`) call `appMain()` directly,
// leaving the no-op default.
//
// See ADR-OBS-001 §2.
//
// Boot path (P040): `coreBoot()` constructs the core dep graph;
// `wireAgendaForBackground()` composes feature deps over it. Both helpers
// are also called by the workmanager background isolate entrypoint
// (see ADR-PLATFORM-007 — parity gate).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:voice_agent/app/app.dart';
import 'package:voice_agent/app/background/register_agenda_refresh.dart';
import 'package:voice_agent/app/background/widget_refresh.dart';
import 'package:voice_agent/app/background/wire_agenda_for_background.dart';
import 'package:voice_agent/core/background/flutter_foreground_task_service.dart';
import 'package:voice_agent/core/background/workmanager_core_boot.dart';
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:voice_agent/core/home_widget/home_widget_provider.dart';
import 'package:voice_agent/core/home_widget/widget_tap_channel.dart';
import 'package:voice_agent/core/notifications/arrival_tap_channel.dart';
import 'package:voice_agent/core/notifications/data/local_notification_service.dart';
import 'package:voice_agent/core/notifications/notification_providers.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:pa_core/core/network/nature_port.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/features/nature/data/api_nature.dart';
import 'package:pa_core/features/openings/data/api_openings.dart';
import 'package:voice_agent/core/providers/recently_opened_provider.dart';
import 'package:pa_core/core/network/pin_writer.dart';
import 'package:pa_core/core/network/progress_port.dart';
import 'package:pa_core/core/network/shopping_proposals_port.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:pa_core/features/chat/data/api_conversation_summaries.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';
import 'package:voice_agent/core/providers/conversation_summary_provider.dart';
import 'package:voice_agent/core/providers/deep_link_providers.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/share/shared_text_channel.dart';
import 'package:voice_agent/core/session_control/session_control_provider.dart';
import 'package:voice_agent/core/session_control/toaster.dart';
import 'package:voice_agent/core/storage/storage_provider.dart';
import 'package:voice_agent/core/storage/storage_service.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_providers.dart';
import 'package:pa_core/features/pins/data/api_pin_writer.dart';
import 'package:pa_core/features/progress/data/api_progress.dart';
import 'package:pa_core/features/routines/data/api_routines_repository.dart';
import 'package:pa_core/features/routines/data/routines_commitment_port.dart';
import 'package:pa_core/features/shopping/data/api_shopping_proposals.dart';
import 'package:pa_core/features/triage/data/api_triages.dart';
import 'package:voice_agent/features/recording/presentation/dictation_button.dart';
import 'package:voice_agent/features/recording/presentation/recording_providers.dart';
import 'package:voice_agent/core/providers/needs_provider.dart';
import 'package:voice_agent/core/providers/mentions_provider.dart';
import 'package:pa_core/features/needs/data/api_needs.dart';
import 'package:pa_core/features/mentions/data/api_mentions.dart';
import 'package:voice_agent/features/files/presentation/file_screens.dart';

/// Optional hook for the dev flavor to wire telemetry between the
/// storage init and `runApp`. The hook receives the live
/// [StorageService] (which the dev-flavor telemetry's durable
/// processor needs) and is awaited before any subsequent boot step,
/// so the very first telemetry event lands before any other layer
/// starts emitting.
typedef AfterStorageInit = Future<void> Function(StorageService storage);

Future<void> appMain({AfterStorageInit? afterStorageInit}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Read the cold-start deep-link payload BEFORE coreBoot() — per
  // ADR-PLATFORM-008, the warm-path callback (registered inside
  // LocalNotificationService.init() which coreBoot triggers) must NOT
  // observe the launch tap. `getNotificationAppLaunchDetails` queries
  // the platform channel directly and does not require plugin initialize.
  final cold = await LocalNotificationService.readColdStartPayload();
  // An arrival alert is posted natively (ADR-NOTIF-003), so its tap comes
  // over its own channel; its route joins the same two channels.
  final arrivalTaps = ArrivalTapChannel();
  final coldArrival = await arrivalTaps.takeInitialRoute();

  // A tap on the home-screen widget comes over its own channel
  // (ADR-PLATFORM-015), in the same two-channel pattern.
  final widgetTaps = WidgetTapChannel();
  final coldWidgetTap = await widgetTaps.takeInitialTap();

  final sharedTexts = SharedTextChannel();
  final coldSharedText = await sharedTexts.takeInitialText();

  FlutterForegroundTaskService.initForegroundTask();

  // P040: single source of truth for core dep construction. Both this
  // foreground path and the workmanager bg isolate call coreBoot() and
  // wireAgendaForBackground(). See ADR-PLATFORM-007.
  final core = await coreBoot();
  final agenda = wireAgendaForBackground(core);

  // P039 T4b — dev-flavor entrypoint hooks in here to boot the durable
  // telemetry pipeline once the storage layer is up. No-op on the
  // stable flavor (hook is null).
  if (afterStorageInit != null) {
    await afterStorageInit(core.storage);
  }

  // Prompt for notification permission once. Idempotent on subsequent
  // launches — OS handles the "already resolved" case. Fire-and-forget; the
  // reconciler short-circuits gracefully if the user denies.
  unawaited(core.notifications.requestPermission());

  // Register the periodic agenda-refresh task. Idempotent (KEEP policy).
  // Per ADR-NET-002 P040 amendment.
  //
  // Best-effort: on iOS Simulator (and on physical iOS without
  // `BGTaskSchedulerPermittedIdentifiers` in Info.plist) workmanager throws
  // `unhandledMethod("registerPeriodicTask")`. Background agenda refresh
  // simply will not run there — that's the expected platform behaviour. Boot
  // must not depend on it.
  try {
    await registerAgendaRefresh();
    // The home-screen widget's read (ADR-PLATFORM-015), on the same dispatcher.
    if (defaultTargetPlatform == TargetPlatform.android) {
      await registerWidgetRefresh();
    }
  } catch (e, st) {
    if (kDebugMode) {
      debugPrint('registerAgendaRefresh failed (continuing): $e\n$st');
    }
  }

  final recovered = await core.storage.recoverStaleSending();
  if (kDebugMode && recovered > 0) {
    debugPrint('Recovered $recovered stale sending items');
  }

  final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

  // Expose the tap stream of LocalNotificationService through the canonical
  // provider in core/providers/ (per ADR-ARCH-008). Cast is safe at this
  // point — `core.notifications` is always a `LocalNotificationService` in
  // production (overridable in tests).
  final tapStream =
      (core.notifications as LocalNotificationService).tapStream;
  // One stream of routes from both kinds of notification. Not broadcast, so
  // an arrival tap during boot waits for App to listen.
  final taps = StreamController<String>();
  tapStream.listen(taps.add);
  arrivalTaps.routes.listen(taps.add);

  final openings = ApiOpenings(core.api, client: 'phone');

  runApp(
    ProviderScope(
      overrides: [
        // Core bundle — injected so widget-tree providers see the same
        // instances coreBoot() built (parity with the bg isolate path).
        storageServiceProvider.overrideWithValue(core.storage),
        appConfigServiceProvider.overrideWithValue(core.configService),
        apiClientProvider.overrideWithValue(core.api),
        notificationServiceProvider.overrideWithValue(core.notifications),

        // Pins write path (P046): core PinWriter port, feature-owned adapter.
        pinWriterProvider.overrideWithValue(ApiPinWriter(core.api)),
        // Shopping proposals: core port, feature-owned adapter (voice-agent#372).
        shoppingProposalsPortProvider
            .overrideWithValue(ApiShoppingProposals(core.api)),
        // Triages of stuck matters: core port, feature-owned adapter (A2).
        triagePortProvider.overrideWithValue(ApiTriages(core.api)),
        // "Nie dziś" and a step's tick, from every screen: core port,
        // feature-owned adapter.
        commitmentPortProvider.overrideWithValue(
          RoutinesCommitmentPort(ApiRoutinesRepository(core.api)),
        ),
        // A conversation's summary on a matter's page, from the chat feature.
        summarizeConversationProvider.overrideWithValue(
          ApiConversationSummaries(core.api).summary,
        ),
        // What moved: core port, feature-owned adapter; the recording
        // feature's button dictates into its field (ADR-AUDIO-018).
        progressPortProvider.overrideWithValue(ApiProgress(core.api)),
        // Kinds and importance: core port, feature-owned adapter.
        naturePortProvider.overrideWithValue(ApiNature(core.api)),
        // What things need, and the links in the owner's texts.
        needsPortProvider.overrideWithValue(ApiNeeds(core.api)),
        readMentionsProvider.overrideWithValue(ApiMentions(core.api).all),
        openTreeFileProvider.overrideWithValue(
          (context, ref, path) =>
              unawaited(openTreePath(context, ref, path, isDir: false)),
        ),
        // What the owner opens: the phone's queue, and the list on Dziś.
        openingsPortProvider.overrideWithValue(openings),
        openingsLogProvider.overrideWith(
          (ref) => startOpeningsLog(ref, openings),
        ),
        dictationButtonProvider.overrideWithValue(
          ({required onText, start = false, onBusy}) =>
              DictationButton(onText: onText, start: start, onBusy: onBusy),
        ),

        // Agenda feature wiring — same instance as the bg isolate will use.
        agendaRepositoryProvider.overrideWithValue(agenda.repository),
        agendaNotificationSchedulerProvider
            .overrideWithValue(agenda.scheduler),

        // Deep-link channels (ADR-PLATFORM-008).
        pendingDeepLinkProvider.overrideWith((ref) => cold ?? coldArrival),
        notificationTapStreamProvider.overrideWith((ref) => taps.stream),
        pendingWidgetTapProvider.overrideWith((ref) => coldWidgetTap),
        widgetTapStreamProvider.overrideWith((ref) => widgetTaps.taps),
        pendingSharedTextProvider.overrideWith((ref) => coldSharedText),
        sharedTextStreamProvider.overrideWith((ref) => sharedTexts.texts),

        // Pre-existing overrides (unchanged from before P040).
        toasterProvider.overrideWithValue(Toaster(scaffoldMessengerKey)),
        handsFreeControlPortProvider.overrideWith(
          (ref) => ref.watch(handsFreeControllerProvider.notifier),
        ),
      ],
      child: App(scaffoldMessengerKey: scaffoldMessengerKey),
    ),
  );
}

