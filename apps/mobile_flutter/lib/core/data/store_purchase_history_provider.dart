import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/store_stock_history.dart';
import 'inventory_repository.dart';
import 'store_pl_repository.dart';

final storePlPurchaseHistoryProvider = FutureProvider.autoDispose
    .family<List<StoreStockAddition>, String>(
      (ref, farm) => ref.watch(storePlRepositoryProvider).purchaseHistory(farm),
    );

/// Warehouse availability follows purchase corrections and every stock balance
/// refresh, including pond stocking and cycle returns.
final storePlAvailablePurchasesProvider = FutureProvider.autoDispose
    .family<List<StoreStockAddition>, String>((ref, farm) async {
      final purchases = await ref.watch(
        storePlPurchaseHistoryProvider(farm).future,
      );
      await ref.watch(storePlBalanceProvider(farm).future);
      return ref
          .watch(storePlRepositoryProvider)
          .availablePurchases(farm, purchases: purchases);
    });

/// The purchase journal includes inventory receipts and the separate PL ledger.
/// Product stock popups continue to use the inventory-only history provider.
final storePurchaseHistoryProvider = FutureProvider.autoDispose
    .family<List<StoreStockAddition>, String>((ref, farm) async {
      final lists = await Future.wait([
        ref.watch(storeStockHistoryProvider(farm).future),
        ref.watch(storePlPurchaseHistoryProvider(farm).future),
      ]);
      final ids = <String>{};
      final rows = [
        for (final row in lists.expand((rows) => rows))
          if (ids.add('${row.data['kind'] ?? 'purchase'}:${row.id}')) row,
      ];
      rows.sort((a, b) {
        final date = (b.purchaseDate ?? DateTime(1)).compareTo(
          a.purchaseDate ?? DateTime(1),
        );
        if (date != 0) return date;
        final time = (b.addedAt ?? DateTime(1)).compareTo(
          a.addedAt ?? DateTime(1),
        );
        return time != 0 ? time : a.id.compareTo(b.id);
      });
      return rows;
    });
