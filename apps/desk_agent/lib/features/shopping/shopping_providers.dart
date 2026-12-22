import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/shopping/data/api_shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

/// `pa_core`'s repository, as the phone's: an item added from the desk is sent
/// as `source: phone` and a tick as `via: phone`. personal-agent knows
/// web / phone / chat (and glasses for a tick); a `desk` value would be a
/// change of its API, which A12 does not make (A12 D2, as A10 D2).
final shoppingRepositoryProvider = Provider<ShoppingRepository>((ref) {
  return ApiShoppingRepository(ref.watch(apiClientProvider));
});
