import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:voice_agent/core/config/app_config.dart';
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:voice_agent/core/home_widget/home_widget_provider.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';
import 'package:voice_agent/core/providers/app_version_provider.dart';
import 'package:voice_agent/core/storage/storage_provider.dart';
import 'package:voice_agent/core/theme/app_colors.dart';
import 'package:voice_agent/core/widgets/glass.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _urlController;
  late final TextEditingController _tokenController;
  late final TextEditingController _groqKeyController;
  String? _urlError;
  _TestStatus _testStatus = _TestStatus.idle;
  ProviderSubscription<AppConfig>? _configSubscription;

  @override
  void initState() {
    super.initState();
    final config = ref.read(appConfigProvider);
    _urlController = TextEditingController(text: config.apiUrl ?? '');
    _tokenController = TextEditingController(text: config.apiToken ?? '');
    _groqKeyController = TextEditingController(text: config.groqApiKey ?? '');
    // listenManual is the correct API for initState — keeps controllers in sync
    // when appConfigProvider emits the loaded value after async secure-storage read.
    _configSubscription = ref.listenManual(appConfigProvider, (_, next) {
      if (_urlController.text.isEmpty) {
        _urlController.text = next.apiUrl ?? '';
      }
      if (_tokenController.text.isEmpty) {
        _tokenController.text = next.apiToken ?? '';
      }
      if (_groqKeyController.text.isEmpty) {
        _groqKeyController.text = next.groqApiKey ?? '';
      }
    });
  }

  @override
  void dispose() {
    _configSubscription?.close();
    _urlController.dispose();
    _tokenController.dispose();
    _groqKeyController.dispose();
    super.dispose();
  }

  bool _isValidUrl(String url) {
    return url.startsWith('http://') || url.startsWith('https://');
  }

  void _onUrlChanged() {
    final url = _urlController.text;
    setState(() {
      if (url.isNotEmpty && !_isValidUrl(url)) {
        _urlError = 'Enter a valid URL starting with http:// or https://';
      } else {
        _urlError = null;
      }
      _testStatus = _TestStatus.idle;
    });
    if (url.isNotEmpty && _isValidUrl(url)) {
      ref.read(appConfigProvider.notifier).updateApiUrl(url);
    }
  }

  void _onTokenFocusLost() {
    final token = _tokenController.text;
    ref.read(appConfigProvider.notifier).updateApiToken(token);
  }

  void _onGroqKeyFocusLost() {
    final key = _groqKeyController.text;
    ref.read(appConfigProvider.notifier).updateGroqApiKey(key);
  }

  Future<void> _testConnection() async {
    final url = _urlController.text;
    if (!_isValidUrl(url)) return;

    setState(() => _testStatus = _TestStatus.testing);

    final apiClient = ref.read(apiClientProvider);
    final token = _tokenController.text;

    final result = await apiClient.testConnection(
      url: url,
      token: token.isNotEmpty ? token : null,
    );

    if (!mounted) return;

    setState(() {
      _testStatus = switch (result) {
        ApiSuccess() => _TestStatus.success,
        ApiPermanentFailure() => _TestStatus.error,
        ApiTransientFailure() => _TestStatus.error,
        ApiNotConfigured() => _TestStatus.error,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final appVersion = ref.watch(appVersionProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      // Grouped glass lists, Wygląd first (off-roadmap S4).
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _buildSectionHeader('Wygląd'),
          GlassList(children: [
          _AppearanceTile(
            mode: config.appearance,
            onChanged: (m) =>
                ref.read(appConfigProvider.notifier).updateAppearance(m),
          ),
          SwitchListTile(
            key: const Key('settings-background-motion'),
            title: const Text('Tło w ruchu'),
            subtitle: const Text('Tło płynie powoli; stoi też przy wyłączonych animacjach Androida'),
            value: config.backgroundMotion,
            onChanged: (v) =>
                ref.read(appConfigProvider.notifier).updateBackgroundMotion(v),
          ),
          ]),
          _buildSectionHeader('API Configuration'),
          GlassList(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              'Connect to a personal-agent backend for knowledge extraction and spoken replies.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: 'API URL',
                hintText: 'http://192.168.x.x:8888/api/v1/voice/transcript',
                helperText: 'Personal agent: http://<host>:8888/api/v1/voice/transcript',
                helperMaxLines: 2,
                errorText: _urlError,
              ),
              keyboardType: TextInputType.url,
              onChanged: (_) => _onUrlChanged(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Focus(
              onFocusChange: (hasFocus) {
                if (!hasFocus) _onTokenFocusLost();
              },
              child: TextField(
                controller: _tokenController,
                decoration: const InputDecoration(
                  labelText: 'API Token',
                ),
                obscureText: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: _urlController.text.isNotEmpty &&
                          _urlError == null &&
                          _testStatus != _TestStatus.testing
                      ? _testConnection
                      : null,
                  child: _testStatus == _TestStatus.testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Test Connection'),
                ),
                const SizedBox(width: 12),
                if (_testStatus == _TestStatus.success)
                  Row(
                    children: [
                      Icon(Icons.check_circle, color: AppColors.of(context).success, size: 20),
                      const SizedBox(width: 4),
                      const Text('Connection successful'),
                    ],
                  ),
                if (_testStatus == _TestStatus.error)
                  Row(
                    children: [
                      Icon(Icons.error, color: Theme.of(context).colorScheme.error, size: 20),
                      const SizedBox(width: 4),
                      const Text('Could not reach server'),
                    ],
                  ),
              ],
            ),
          ),
          ]),
          _buildSectionHeader('Transcription'),
          GlassList(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Focus(
              onFocusChange: (hasFocus) {
                if (!hasFocus) _onGroqKeyFocusLost();
              },
              child: TextField(
                controller: _groqKeyController,
                decoration: const InputDecoration(
                  labelText: 'Groq API Key',
                  hintText: 'gsk_...',
                ),
                obscureText: true,
              ),
            ),
          ),
          ListTile(
            title: const Text('Language'),
            trailing: DropdownButton<String>(
              value: config.language,
              onChanged: (v) {
                if (v != null) {
                  ref.read(appConfigProvider.notifier).updateLanguage(v);
                }
              },
              items: const [
                DropdownMenuItem(value: 'auto', child: Text('Auto')),
                DropdownMenuItem(value: 'pl', child: Text('Polish')),
                DropdownMenuItem(value: 'en', child: Text('English')),
              ],
            ),
          ),
          ]),
          _buildSectionHeader('General'),
          GlassList(children: [
          SwitchListTile(
            title: const Text('Auto-send'),
            subtitle: const Text('Send transcripts automatically'),
            value: config.autoSend,
            onChanged: (v) {
              ref.read(appConfigProvider.notifier).updateAutoSend(v);
            },
          ),
          SwitchListTile(
            title: const Text('Keep history'),
            subtitle: const Text('Store transcripts locally'),
            value: config.keepHistory,
            onChanged: (v) {
              ref.read(appConfigProvider.notifier).updateKeepHistory(v);
            },
          ),
          SwitchListTile(
            key: const Key('tts-enabled-tile'),
            title: const Text('Read API response aloud'),
            subtitle: const Text('Play server replies via text-to-speech'),
            value: config.ttsEnabled,
            onChanged: (v) {
              ref.read(appConfigProvider.notifier).updateTtsEnabled(v);
            },
          ),
          SwitchListTile(
            key: const Key('audio-feedback-tile'),
            title: const Text('Audio feedback'),
            subtitle: const Text('Play sounds during transcription and sync'),
            value: config.audioFeedbackEnabled,
            onChanged: (v) {
              ref.read(appConfigProvider.notifier).updateAudioFeedbackEnabled(v);
            },
          ),
          ]),
          _buildSectionHeader('Przypomnienia'),
          GlassList(children: [
            SwitchListTile(
              key: const Key('reminders-enabled-tile'),
              title: const Text('Dźwięk przed zdarzeniem z godziną'),
              subtitle: const Text(
                  'Spotkania i zobowiązania z godziną z dzisiejszej agendy'),
              value: config.remindersEnabled,
              onChanged: (v) {
                ref.read(appConfigProvider.notifier).updateRemindersEnabled(v);
              },
            ),
            ListTile(
              enabled: config.remindersEnabled,
              title: const Text('Wyprzedzenie'),
              subtitle: const Text('Na ile minut przed startem; 0 = w momencie'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove),
                    onPressed: config.remindersEnabled &&
                            config.reminderLeadMinutes >
                                AppConfig.minReminderLeadMinutes
                        ? () => ref
                            .read(appConfigProvider.notifier)
                            .updateReminderLeadMinutes(
                                config.reminderLeadMinutes - 1)
                        : null,
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      config.reminderLeadMinutes == 0
                          ? 'w punkt'
                          : '${config.reminderLeadMinutes} min',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add),
                    onPressed: config.remindersEnabled &&
                            config.reminderLeadMinutes <
                                AppConfig.maxReminderLeadMinutes
                        ? () => ref
                            .read(appConfigProvider.notifier)
                            .updateReminderLeadMinutes(
                                config.reminderLeadMinutes + 1)
                        : null,
                  ),
                ],
              ),
            ),
          ]),
          _buildSectionHeader('Voice Activity Detection'),
          GlassList(children: [
          ListTile(
            key: const Key('advanced-vad-tile'),
            title: const Text('Advanced (VAD)'),
            subtitle: const Text('Speech detection tuning'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/advanced'),
          ),
          // Record's screen since V1 of the redesign: the voice session's
          // segments and the phone's own transcript queue and history.
          ListTile(
            key: const Key('record-diagnostics-tile'),
            title: const Text('Nagrywanie i historia'),
            subtitle: const Text('Segmenty sesji, wysłane i nieudane transkrypcje'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/record'),
          ),
          if (Platform.isAndroid)
            // The home-screen widget (ADR-PLATFORM-015): Android's own dialog
            // places it, without a drag on the launcher.
            ListTile(
              key: const Key('home-widget-tile'),
              title: const Text('Dodaj widżet Dziś'),
              subtitle: const Text('Kalorie, zadania i sprawy na ekranie głównym'),
              trailing: const Icon(Icons.add_to_home_screen),
              onTap: () async {
                final asked = await ref.read(homeWidgetProvider).requestPlace();
                if (!asked && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Ten ekran główny nie dodaje widżetów z aplikacji'),
                  ));
                }
              },
            ),
          ]),
          if (Platform.isAndroid) ...[
            _buildSectionHeader('Location'),
            GlassList(children: [
            ListTile(
              key: const Key('location-log-tile'),
              title: const Text('Dziennik lokalizacji'),
              subtitle: const Text('Odczyty GPS dla personal-agent'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/location'),
            ),
            ]),
          ],
          // P040 test-infra: debug entry for inspecting pending OS
          // notifications + firing one in 2 s. Debug-mode only — the
          // tile is invisible on release builds.
          if (kDebugMode) _buildSectionHeader('Debug'),
          if (kDebugMode)
            GlassList(children: [ListTile(
              key: const Key('notifications-debug-tile'),
              title: const Text('Notifications (debug)'),
              subtitle: const Text('Inspect pending notifications + fire-now'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  context.push('/settings/notifications-debug'),
            )]),
          _buildSectionHeader('About'),
          GlassList(children: [
          ListTile(
            title: const Text('Version'),
            trailing: Text(
              appVersion.maybeWhen(
                data: (v) => v.display,
                orElse: () => '…',
              ),
            ),
          ),
          FutureBuilder<String>(
            future: ref.read(storageServiceProvider).getDeviceId(),
            builder: (context, snapshot) {
              final deviceId = snapshot.data ?? '...';
              return ListTile(
                title: const Text('Device ID'),
                subtitle: Text(deviceId),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: deviceId));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Device ID copied')),
                  );
                },
              );
            },
          ),
          ]),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 16, 8),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: 1.4,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

enum _TestStatus { idle, testing, success, error }

/// Jasny / Ciemny (off-roadmap S1). Until the owner picks one the app follows
/// the phone, and the switch shows the mode the phone has now.
class _AppearanceTile extends StatelessWidget {
  const _AppearanceTile({required this.mode, required this.onChanged});

  final AppearanceMode mode;
  final ValueChanged<AppearanceMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final shown = switch (mode) {
      AppearanceMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark
            ? AppearanceMode.dark
            : AppearanceMode.light,
      _ => mode,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SegmentedButton<AppearanceMode>(
        key: const Key('settings-appearance'),
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: AppearanceMode.light,
            icon: Icon(Icons.light_mode_outlined),
            label: Text('Jasny'),
          ),
          ButtonSegment(
            value: AppearanceMode.dark,
            icon: Icon(Icons.dark_mode_outlined),
            label: Text('Ciemny'),
          ),
        ],
        selected: {shown},
        onSelectionChanged: (s) => onChanged(s.single),
      ),
    );
  }
}
