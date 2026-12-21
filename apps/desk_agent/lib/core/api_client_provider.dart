import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/api_client.dart';

import 'package:desk_agent/config/desk_config_provider.dart';

/// The personal-agent client, built from the saved config. Rebuilds whenever
/// the address or token changes.
final apiClientProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(deskConfigProvider);
  return ApiClient(baseUrl: config.apiBaseUrl, token: config.apiToken);
});
