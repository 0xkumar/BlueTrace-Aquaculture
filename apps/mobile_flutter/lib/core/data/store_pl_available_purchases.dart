part of 'store_pl_repository.dart';

extension StorePlAvailablePurchases on StorePlRepository {
  /// Only original purchases with PL still in Store. The purchase journal keeps
  /// all purchases; stocking and crop-return movements never become purchases.
  Future<List<StoreStockAddition>> availablePurchases(
    String farm, {
    List<StoreStockAddition>? purchases,
  }) async {
    if (farm.trim().isEmpty) throw const FormatException('Choose a farm.');
    final List<Map<String, dynamic>> remaining;
    if (!demo) {
      try {
        final result = await _db.rpc(
          'get_store_pl_available_purchases',
          params: {'p_farm': farm},
        );
        remaining = (result as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
      } on PostgrestException catch (error) {
        _rethrowDatabaseError(error);
      }
    } else {
      remaining = await _serialized(() async {
        await _checkAccess(farm, removing: false, reading: true);
        return _demoAvailablePlPurchases(await _records(), farm);
      });
    }
    final quantities = <String, Map<String, dynamic>>{};
    for (final row in remaining) {
      final id = row['id'];
      final purchased = row['remaining_purchased_pl'];
      final bonus = row['remaining_bonus_pl'];
      final total = row['remaining_quantity'];
      if (id is! String ||
          purchased is! num ||
          bonus is! num ||
          total is! num ||
          !purchased.isFinite ||
          !bonus.isFinite ||
          !total.isFinite ||
          purchased < 0 ||
          bonus < 0 ||
          purchased != purchased.round() ||
          bonus != bonus.round() ||
          purchased + bonus != total ||
          total <= 0 ||
          quantities.containsKey(id)) {
        throw const FormatException('Invalid available PL purchase quantity.');
      }
      quantities[id] = {
        'remaining_purchased_pl': purchased.toInt(),
        'remaining_bonus_pl': bonus.toInt(),
        'remaining_quantity': total.toInt(),
      };
    }
    final history = purchases ?? await purchaseHistory(farm);
    final receipts = {for (final purchase in history) purchase.id: purchase};
    final result = <StoreStockAddition>[];
    // The projection is in actual receipt insertion order, oldest first. Chosen
    // reporting dates must not change which purchases remain in the warehouse.
    for (final entry in quantities.entries) {
      final purchase = receipts[entry.key];
      final available = entry.value;
      if (purchase == null ||
          (available['remaining_quantity'] as int) > purchase.quantity ||
          (available['remaining_purchased_pl'] as int) >
              ((purchase.data['purchased_pl'] as num?)?.toInt() ?? 0) ||
          (available['remaining_bonus_pl'] as int) >
              ((purchase.data['bonus_pl'] as num?)?.toInt() ?? 0)) {
        throw const FormatException(
          'PL purchases changed. Refresh the warehouse and try again.',
        );
      }
      result.add(StoreStockAddition({...purchase.data, ...available}));
    }
    return result;
  }
}

/// Quantity attribution mirrors the server projection. Each component consumes
/// the oldest available purchase. Pond reductions restore the purchase portions
/// allocated to that pond, preserving availability across stocking corrections.
List<Map<String, dynamic>> _demoAvailablePlPurchases(
  List<Map<String, dynamic>> rows,
  String farm,
) {
  final purchases = <Map<String, dynamic>>[];
  final crops = <String, Map<String, ({int purchased, int bonus})>>{};
  for (final row in rows) {
    final payload = row['payload'] as Map;
    if (payload['p_farm'] != farm) continue;
    final removing = payload['p_removing'] == true;
    final crop =
        (row['cycle_id'] ?? row['edit_crop_id'] ?? row['crop_id']) as String?;
    final returning = !removing && row['edit_crop_id'] != null;
    var purchased = payload['p_purchased'] as int;
    var bonus = payload['p_bonus'] as int;
    if (!removing && !returning) {
      // Metadata-only cycle edits have zero quantity and are not purchases.
      if (crop == null) {
        purchases.add({
          'id': row['id'],
          'remaining_purchased_pl': purchased,
          'remaining_bonus_pl': bonus,
        });
      }
      continue;
    }
    final allocation = crop == null
        ? <String, ({int purchased, int bonus})>{}
        : crops.putIfAbsent(crop, () => {});
    for (final purchase in purchases) {
      if (purchased == 0 && bonus == 0) break;
      final id = purchase['id'] as String;
      final allocated = allocation[id] ?? (purchased: 0, bonus: 0);
      final availablePurchased = returning
          ? allocated.purchased
          : purchase['remaining_purchased_pl'] as int;
      final availableBonus = returning
          ? allocated.bonus
          : purchase['remaining_bonus_pl'] as int;
      final takePurchased = purchased < availablePurchased
          ? purchased
          : availablePurchased;
      final takeBonus = bonus < availableBonus ? bonus : availableBonus;
      final direction = returning ? 1 : -1;
      purchase['remaining_purchased_pl'] =
          (purchase['remaining_purchased_pl'] as int) +
          direction * takePurchased;
      purchase['remaining_bonus_pl'] =
          (purchase['remaining_bonus_pl'] as int) + direction * takeBonus;
      if (crop != null) {
        allocation[id] = (
          purchased: allocated.purchased - direction * takePurchased,
          bonus: allocated.bonus - direction * takeBonus,
        );
      }
      purchased -= takePurchased;
      bonus -= takeBonus;
    }
    if (purchased != 0 || bonus != 0) {
      throw const FormatException(
        'PL availability does not match its stock ledger. Contact support.',
      );
    }
  }
  return [
    for (final purchase in purchases)
      if ((purchase['remaining_purchased_pl'] as int) +
              (purchase['remaining_bonus_pl'] as int) >
          0)
        {
          ...purchase,
          'remaining_quantity':
              (purchase['remaining_purchased_pl'] as int) +
              (purchase['remaining_bonus_pl'] as int),
        },
  ];
}
