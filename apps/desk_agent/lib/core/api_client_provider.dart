import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/api_client.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/mentions/linking_api_client.dart';

/// The links picked with @ and not saved yet.
final pickedMentionsProvider = Provider<PickedMentions>(
  (ref) => PickedMentions(),
);

/// Raised when a text was saved and its links were not; the window says so.
final mentionsNotKeptProvider = StateProvider<int>((ref) => 0);

/// The personal-agent client, built from the saved config. Rebuilds whenever
/// the address or token changes.
final apiClientProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(deskConfigProvider);
  return LinkingApiClient(
    baseUrl: config.apiBaseUrl,
    token: config.apiToken,
    picked: ref.watch(pickedMentionsProvider),
    onFailed: () => ref.read(mentionsNotKeptProvider.notifier).state++,
  );
});
