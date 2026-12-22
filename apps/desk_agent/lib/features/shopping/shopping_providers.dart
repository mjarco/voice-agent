import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/shopping/data/api_shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_repository.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final shoppingRepositoryProvider = Provider<ShoppingRepository>((ref) {
  return ApiShoppingRepository(ref.watch(apiClientProvider));
});
