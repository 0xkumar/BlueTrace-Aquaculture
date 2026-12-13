part of 'inventory_repository.dart';

extension StoreLifecycleRepository on InventoryRepository {
  Future<void> assertDemoFarmActive(String farm) async {
    if (demo &&
        ((await SharedPreferences.getInstance()).getStringList(
                  FarmResetRepository.resetDemoFarmsKey,
                ) ??
                [])
            .contains(farm)) {
      throw const FormatException(
        'This farm was reset. Close this screen and reopen the current farm.',
      );
    }
  }

  bool _demoReceiptProtected(Map<String, dynamic> state, String receipt) =>
      (state['usage'] as List).any(
        (usage) =>
            usage['protected'] == true &&
            (usage['allocations'] as List).any((a) => a['receipt'] == receipt),
      );

  Future<StorePurchaseDependencies> purchaseDependencies(
    String farm,
    String receipt,
  ) async {
    if (!demo) {
      final result = await db.rpc(
        'get_store_purchase_dependencies',
        params: {'p_farm': farm, 'p_receipt': receipt},
      );
      return StorePurchaseDependencies(
        Map<String, dynamic>.from(result as Map),
      );
    }
    await assertDemoFarmActive(farm);
    if ((await _demoActor()).role != 'OWNER') {
      throw const FormatException(
        'Only the farm owner can review purchase dependencies.',
      );
    }
    final state = await _state();
    final productIds = (state['products'] as List)
        .where((p) => p['farm_id'] == farm)
        .map((p) => p['id'])
        .toSet();
    final row = (state['receipts'] as List)
        .where(
          (r) => r['id'] == receipt && productIds.contains(r['product_id']),
        )
        .firstOrNull;
    if (row == null) {
      throw const FormatException(
        'This purchase no longer exists. Refresh Store.',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final ponds = {
      for (final raw
          in prefs.getStringList(QuickInputRepository.pondsKey) ?? [])
        (jsonDecode(raw) as Map)['id']: jsonDecode(raw) as Map,
    };
    final items = <Map<String, dynamic>>[];
    for (final removing in [false, true]) {
      for (final usage
          in state[removing ? 'removals' : 'usage'] as List? ?? []) {
        final allocations = (usage['allocations'] as List? ?? []).where(
          (a) => a['receipt'] == receipt,
        );
        if (allocations.isEmpty) continue;
        items.add({
          'id': usage['id'] ?? usage['key'],
          'kind': removing ? 'Removal' : usage['source'],
          'pond_id': usage['pond_id'],
          'pond_name': ponds[usage['pond_id']]?['name'],
          'crop_id': usage['crop_id'],
          'activity_date':
              usage['activity_date'] ??
              usage['record_date'] ??
              usage['created_at'],
          'total_quantity': usage['quantity'],
          'purchase_quantity': allocations.fold<double>(
            0,
            (sum, a) => sum + (a['quantity'] as num).toDouble(),
          ),
          'protected': usage['protected'] == true,
          'closed': usage['closed'] == true,
          'source_key': usage['key'],
          'revision': usage['revision'] ?? 0,
        });
      }
    }
    final owner = (await _demoActor()).role == 'OWNER';
    return StorePurchaseDependencies({
      'revision': row['revision'] ?? 0,
      'quantity': row['quantity'],
      'remaining': row['remaining'],
      'blocked': row['usage_blocked_at'] != null,
      'protected': items.any((item) => item['protected'] == true),
      'can_delete':
          owner && items.isEmpty && row['quantity'] == row['remaining'],
      'can_manage': owner,
      'items': items,
    });
  }

  Future<void> setPurchaseBlocked({
    required String farmId,
    required String receiptId,
    required bool blocked,
    required int expectedRevision,
    required String request,
  }) {
    Future<void> action() async {
      if (!demo) {
        await db.rpc(
          'set_store_purchase_blocked',
          params: {
            'p_request': request,
            'p_farm': farmId,
            'p_receipt': receiptId,
            'p_blocked': blocked,
            'p_expected_revision': expectedRevision,
          },
        );
        return;
      }
      if ((await _demoActor()).role != 'OWNER') {
        throw const FormatException(
          'Only the farm owner can block or restore stock.',
        );
      }
      final state = await _state();
      final products = (state['products'] as List)
          .where((p) => p['farm_id'] == farmId)
          .map((p) => p['id'])
          .toSet();
      final row = (state['receipts'] as List)
          .where(
            (r) => r['id'] == receiptId && products.contains(r['product_id']),
          )
          .firstOrNull;
      if (row == null) {
        throw const FormatException(
          'This purchase no longer exists. Refresh Store.',
        );
      }
      final requests =
          state.putIfAbsent('lifecycle_requests', () => <dynamic>[]) as List;
      final signature = jsonEncode([
        farmId,
        receiptId,
        blocked,
        expectedRevision,
      ]);
      final previous = requests
          .where((r) => r['request'] == request)
          .firstOrNull;
      if (previous != null) {
        if (previous['payload'] != signature) {
          throw const FormatException(
            'This request was already used with different details.',
          );
        }
        return;
      }
      final product = (state['products'] as List).firstWhere(
        (p) => p['id'] == row['product_id'],
      );
      if ((row['revision'] as num? ?? 0).toInt() != expectedRevision) {
        throw const FormatException(
          'This purchase changed. Reopen it and try again.',
        );
      }
      requests.add({
        'request': request,
        'payload': signature,
        'previous': Map<String, dynamic>.from(row),
      });
      if ((row['usage_blocked_at'] != null) != blocked) {
        await _activity(
          state,
          farmId,
          blocked ? 'stock_blocked' : 'stock_unblocked',
          key: 'store_lifecycle_requests:$request',
          before: {
            ...demoActivitySnapshot(row, product: product),
            'availability': row['usage_blocked_at'] == null
                ? 'Available'
                : 'Blocked',
          },
          after: {
            ...demoActivitySnapshot(row, product: product),
            'availability': blocked ? 'Blocked' : 'Available',
          },
        );
      }
      row['usage_blocked_at'] = blocked
          ? DateTime.now().toUtc().toIso8601String()
          : null;
      row['revision'] = expectedRevision + 1;
      await _persistDemoStoreEdit(state, {});
    }

    return demo ? _serialized(action) : action();
  }

  Future<void> setVariantRetired({
    required String farmId,
    required String productId,
    required bool retired,
  }) {
    Future<void> action() async {
      if (!demo) {
        await db.rpc(
          'set_store_variant_retired',
          params: {
            'p_farm': farmId,
            'p_product': productId,
            'p_retired': retired,
          },
        );
        return;
      }
      if ((await _demoActor()).role != 'OWNER') {
        throw const FormatException(
          'Only the farm owner can retire or restore pack options.',
        );
      }
      final state = await _state();
      final product = (state['products'] as List)
          .where((p) => p['id'] == productId && p['farm_id'] == farmId)
          .firstOrNull;
      if (product == null) {
        throw const FormatException('This pack option no longer exists.');
      }
      if ((product['retired_at'] != null) == retired) return;
      await _activity(
        state,
        farmId,
        retired ? 'pack_retired' : 'pack_restored',
        before: demoActivitySnapshot(product, variant: true),
        after: {
          ...demoActivitySnapshot(product, variant: true),
          'status': retired
              ? 'Retired'
              : product['archived_at'] != null
              ? 'Archived'
              : 'Available',
        },
      );
      product['retired_at'] = retired
          ? DateTime.now().toUtc().toIso8601String()
          : null;
      await _persistDemoStoreEdit(state, {});
    }

    return demo ? _serialized(action) : action();
  }

  Future<void> reverseRemoval({
    required String farmId,
    required String removalId,
    required int expectedRevision,
    required String request,
  }) {
    Future<void> action() async {
      if (!demo) {
        await db.rpc(
          'delete_store_removal',
          params: {
            'p_request': request,
            'p_farm': farmId,
            'p_removal': removalId,
            'p_expected_revision': expectedRevision,
          },
        );
        return;
      }
      if ((await _demoActor()).role != 'OWNER') {
        throw const FormatException(
          'Only the farm owner can reverse stock removals.',
        );
      }
      final state = await _state();
      final requests =
          state.putIfAbsent('lifecycle_requests', () => <dynamic>[]) as List;
      final signature = jsonEncode([
        'reverse',
        farmId,
        removalId,
        expectedRevision,
      ]);
      final previous = requests
          .where((r) => r['request'] == request)
          .firstOrNull;
      if (previous != null) {
        if (previous['payload'] != signature) {
          throw const FormatException(
            'This request was already used with different details.',
          );
        }
        return;
      }
      final removals = state['removals'] as List? ?? [];
      final row = removals.where((r) => r['id'] == removalId).firstOrNull;
      final product = (state['products'] as List)
          .where((p) => p['id'] == row?['product_id'] && p['farm_id'] == farmId)
          .firstOrNull;
      if (row == null || product == null) {
        throw const FormatException(
          'This stock removal no longer exists. Refresh Store.',
        );
      }
      if ((row['revision'] as num? ?? 0).toInt() != expectedRevision) {
        throw const FormatException(
          'This removal changed. Reopen it and try again.',
        );
      }
      requests.add({
        'request': request,
        'payload': signature,
        'previous': jsonDecode(jsonEncode(row)),
      });
      final amount = (row['quantity'] as num).toDouble();
      await _resize(state, Map<String, dynamic>.from(row), 0);
      _shiftDemoStockSnapshots(state, product, row, amount, removing: true);
      removals.remove(row);
      await _activity(
        state,
        farmId,
        'stock_removal_reversed',
        key: 'store_lifecycle_requests:$request',
        before: demoActivitySnapshot(row, product: product),
      );
      await _persistDemoStoreEdit(state, {});
    }

    return demo ? _serialized(action) : action();
  }
}
