import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/shopping/data/api_shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_models.dart';
import 'package:pa_core/features/shopping/domain/shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_state.dart';

import 'package:desk_agent/core/api_client_provider.dart';

final shoppingRepositoryProvider = Provider<ShoppingRepository>((ref) {
  return ApiShoppingRepository(ref.watch(apiClientProvider));
});

/// The "to buy" list with the store-type catalogue that labels it.
class ShoppingData {
  const ShoppingData({required this.catalogue, required this.items});
  final ShoppingCatalogue catalogue;
  final List<ShoppingItem> items;
}

/// The owner's shopping list (what's to buy) plus the store catalogue, read
/// from personal-agent. Read-only in this slice (A3 D8); adding and ticking
/// come later. Refetched on refresh and whenever the client changes.
final shoppingProvider = FutureProvider.autoDispose<ShoppingData>((ref) async {
  final repo = ref.watch(shoppingRepositoryProvider);
  final catalogue = await repo.fetchCatalogue();
  final items = await repo.fetchItems(ShoppingView.toBuy);
  return ShoppingData(catalogue: catalogue, items: items);
});
