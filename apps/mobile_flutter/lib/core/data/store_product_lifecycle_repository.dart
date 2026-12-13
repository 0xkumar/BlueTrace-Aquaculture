part of 'inventory_repository.dart';

extension StoreProductLifecycleRepository on InventoryRepository {
  void _refreshDemoProductLifecycle(
    Map<String, dynamic> state, {
    String? baseline,
  }) {
    final now = baseline ?? DateTime.now().toUtc().toIso8601String();
    for (final product in state['products'] as List) {
      final receipts = (state['receipts'] as List)
          .where((r) => r['product_id'] == product['id'])
          .toList();
      final remaining = receipts.fold<num>(
        0,
        (sum, r) => sum + (r['remaining'] as num),
      );
      product['ever_used'] =
          product['ever_used'] == true ||
          receipts.any(
            (r) => r['ever_used'] == true || r['remaining'] < r['quantity'],
          ) ||
          (state['usage'] as List? ?? []).any(
            (u) =>
                u['product_id'] == product['id'] && (u['quantity'] as num) > 0,
          );
      if (remaining > 0) {
        product['out_of_stock_since'] = null;
        product['selection_hidden'] = false;
      } else {
        product['out_of_stock_since'] ??= now;
      }
    }
  }

  Future<List<String>> purchaseWithCategoryNotice(
    InventoryPurchase purchase,
    String request,
  ) async {
    if (!demo) {
      try {
        final result = await db.rpc(
          'add_store_purchase_with_notice',
          params: purchase.params(request),
        );
        return List<String>.from(
          (result as Map)['conflicting_categories'] as List,
        );
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202') {
          throw const FormatException(
            'Store changes need the latest database update. Please contact support.',
          );
        }
        rethrow;
      }
    }
    await this.purchase(purchase, request);
    final identity = storeProductIdentityName(
      category: purchase.category,
      name: purchase.name,
      brand: purchase.effectiveBrand,
      feedCode: purchase.effectiveFeedCode,
    );
    // Read the committed demo ledger directly. A pending suggestion lookup
    // must never delay a successfully saved purchase's notice.
    final state = await _state();
    final items = <InventoryItem>[
      for (final product in state['products'] as List)
        if (product['farm_id'] == purchase.farmId)
          InventoryItem({
            ...Map<String, dynamic>.from(product),
            'has_purchases': (state['receipts'] as List).any(
              (r) => r['product_id'] == product['id'],
            ),
            'remaining': (state['receipts'] as List)
                .where((r) => r['product_id'] == product['id'])
                .fold<num>(0, (sum, r) => sum + (r['remaining'] as num)),
          }),
    ];
    return items
        .where(
          (p) =>
              p.isSelectable &&
              !p.isRetired &&
              p.category != purchase.category &&
              storeProductNameKey(p.rawName) == storeProductNameKey(identity),
        )
        .map((p) => p.category)
        .toSet()
        .toList()
      ..sort();
  }
}
