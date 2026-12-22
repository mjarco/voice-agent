import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/shopping_proposals_port.dart';
import 'package:pa_core/features/shopping/data/api_shopping_proposals.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// Shopping proposals (personal-agent ADR-API-108), read and answered on Zakupy
/// and under a reply in a conversation. In core because features do not import
/// each other: both use this one port (A12).
final deskShoppingProposalsProvider = Provider<ShoppingProposalsPort>((ref) {
  return ApiShoppingProposals(ref.watch(apiClientProvider));
});
