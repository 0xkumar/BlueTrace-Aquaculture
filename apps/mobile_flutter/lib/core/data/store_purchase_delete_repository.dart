part of 'inventory_repository.dart';

extension StorePurchaseDeleteRepository on InventoryRepository {
  Future<void> deletePurchase({
    required String farmId,
    required String receiptId,
    required int expectedRevision,
    required String request,
  }) {
    Future<void> action() async {
      if (farmId.trim().isEmpty ||
          receiptId.trim().isEmpty ||
          request.trim().isEmpty ||
          expectedRevision < 0) {
        throw const FormatException('Choose a saved purchase to delete.');
      }
      if (!demo) {
        try {
          await db.rpc(
            'delete_store_purchase',
            params: {
              'p_request': request,
              'p_farm': farmId,
              'p_entry': receiptId,
              'p_kind': 'purchase',
              'p_expected_revision': expectedRevision,
            },
          );
        } on PostgrestException catch (error) {
          if (error.code == 'PGRST202') {
            throw const FormatException(
              'Purchase deletion needs the latest database update. Please contact support.',
            );
          }
          rethrow;
        }
        return;
      }
      final state = await _state();
      final actor = await _demoActor();
      if (actor.role != 'OWNER') {
        throw const FormatException(
          'Only the farm owner can delete purchases.',
        );
      }
      final signature = jsonEncode([farmId, receiptId, expectedRevision]);
      final deletions =
          state.putIfAbsent('purchase_deletions', () => <dynamic>[]) as List;
      final prior = deletions
          .where((entry) => entry['request'] == request)
          .firstOrNull;
      if (prior != null) {
        if (prior['payload'] != signature ||
            prior['actor'] != actor.name ||
            prior['role'] != actor.role ||
            !await _isOwnDemoPurchase(Map<String, dynamic>.from(prior))) {
          throw const FormatException(
            'This deletion request was already used with different details.',
          );
        }
        return;
      }
      final receipts = state['receipts'] as List;
      final row = receipts
          .where((entry) => entry['id'] == receiptId)
          .firstOrNull;
      final product = (state['products'] as List)
          .where(
            (item) =>
                item['id'] == row?['product_id'] && item['farm_id'] == farmId,
          )
          .firstOrNull;
      if (row == null || product == null) {
        throw const FormatException(
          'This purchase is no longer in your farm’s Store.',
        );
      }
      if (actor.role != 'OWNER' &&
          !await _isOwnDemoPurchase(Map<String, dynamic>.from(row))) {
        throw const FormatException(
          'You can delete only your own unused purchases.',
        );
      }
      if ((row['revision'] as num? ?? 0) != expectedRevision) {
        throw const FormatException(
          'This purchase changed. Reopen it and try again.',
        );
      }
      if (row['quantity'] != row['remaining'] ||
          _demoReceiptHasAllocations(state, receiptId)) {
        throw const FormatException(
          'This purchase has already supplied stock and cannot be deleted.',
        );
      }
      final prefs = await SharedPreferences.getInstance();
      deletions.add({
        'entry_id': receiptId,
        'request': request,
        'payload': signature,
        'actor': actor.name,
        'role': actor.role,
        'entered_by':
            prefs.getString('aqualedger.demo.account-phone.v1') ?? 'demo-owner',
        'previous_value': jsonDecode(jsonEncode(row)),
      });
      _shiftDemoStockSnapshots(
        state,
        product,
        row,
        -(row['quantity'] as num).toDouble(),
        removing: false,
      );
      receipts.remove(row);
      await _activity(
        state,
        farmId,
        'purchase_deleted',
        key: 'store_purchase_deletions:purchase:$receiptId',
        before: demoActivitySnapshot(row, product: product),
      );
      product['stock_total'] = receipts
          .where((entry) => entry['product_id'] == product['id'])
          .fold<double>(
            0,
            (sum, entry) => sum + (entry['remaining'] as num).toDouble(),
          );
      if (product['stock_total'] == 0 &&
          product['ever_used'] != true &&
          !receipts.any((r) => r['product_id'] == product['id']) &&
          !(state['usage'] as List).any(
            (u) => u['product_id'] == product['id'],
          ) &&
          !(state['removals'] as List? ?? []).any(
            (r) => r['product_id'] == product['id'],
          )) {
        (state['products'] as List).remove(product);
      }
      await _persistDemoStoreEdit(state, {});
    }

    return demo ? _serialized(action) : action();
  }
}
