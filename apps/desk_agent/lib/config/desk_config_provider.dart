import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/desk_config_service.dart';

final deskConfigServiceProvider =
    Provider<DeskConfigService>((ref) => DeskConfigService());

final deskConfigProvider =
    StateNotifierProvider<DeskConfigNotifier, DeskConfig>((ref) {
  return DeskConfigNotifier(ref.watch(deskConfigServiceProvider));
});

class DeskConfigNotifier extends StateNotifier<DeskConfig> {
  DeskConfigNotifier(this._service) : super(const DeskConfig()) {
    _load();
  }

  final DeskConfigService _service;
  final _loadCompleter = Completer<void>();

  /// Completes when the initial load from storage finishes (even on error),
  /// so awaiting it never hangs.
  Future<void> get loadCompleted => _loadCompleter.future;

  Future<void> _load() async {
    try {
      state = await _service.load();
    } finally {
      if (!_loadCompleter.isCompleted) _loadCompleter.complete();
    }
  }

  Future<void> updateApiBaseUrl(String url) async {
    await _service.saveApiBaseUrl(url);
    state = state.copyWith(apiBaseUrl: url.trim());
  }

  Future<void> updateApiToken(String token) async {
    await _service.saveApiToken(token);
    state = state.copyWith(apiToken: token.trim().isEmpty ? null : token.trim());
  }

  Future<void> updateRemindersEnabled(bool enabled) async {
    await _service.saveRemindersEnabled(enabled);
    state = state.copyWith(remindersEnabled: enabled);
  }

  Future<void> updateReminderLeadMinutes(int minutes) async {
    final clamped = minutes.clamp(
      DeskConfig.minReminderLeadMinutes,
      DeskConfig.maxReminderLeadMinutes,
    );
    await _service.saveReminderLeadMinutes(clamped);
    state = state.copyWith(reminderLeadMinutes: clamped);
  }
}
