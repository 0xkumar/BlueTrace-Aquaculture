part of 'inventory_repository.dart';

extension StoreEditRepository on InventoryRepository {
  Future<List<StoreEditEntry>> editHistory(String farm) async {
    if (!demo) {
      const limit = 100;
      final result = <StoreEditEntry>[];
      final ids = <String>{};
      var offset = 0;
      while (true) {
        final rows = InventoryRepository._rows(
          await db.rpc(
            'get_store_edit_history',
            params: {'p_farm': farm, 'p_offset': offset, 'p_limit': limit},
          ),
        );
        for (final row in rows) {
          if (ids.add('${row['kind']}:${row['id']}')) {
            result.add(StoreEditEntry(row));
          }
        }
        offset += rows.length;
        if (rows.length < limit) return result;
      }
    }
    final state = await _state();
    final actor = await _demoActor();
    final products = {
      for (final row in InventoryRepository._rows(state['products']))
        if (row['farm_id'] == farm) row['id']: row,
    };
    final rows = <StoreEditEntry>[];
    for (final removing in [false, true]) {
      for (final row in InventoryRepository._rows(
        state[removing ? 'removals' : 'receipts'] ?? [],
      )) {
        final product = products[row['product_id']];
        if (product == null) continue;
        final consumed = removing
            ? 0.0
            : _editRound(
                (row['quantity'] as num).toDouble() -
                    (row['remaining'] as num).toDouble(),
                3,
              );
        var input = removing ? <String, dynamic>{} : _demoPurchaseInput(row);
        if (removing && row['edited_purchase_quantity'] != null) {
          input = {
            'purchase_quantity': row['edited_purchase_quantity'],
            'purchase_unit': row['edited_purchase_unit'],
          };
        } else if (removing && row['payload'] is String) {
          final payload = jsonDecode(row['payload'] as String);
          if (payload is List && payload.length >= 4) {
            input = {
              'purchase_quantity': payload[2],
              'purchase_unit': payload[3],
            };
          }
        }
        rows.add(
          StoreEditEntry({
            ...product,
            ...row,
            ...input,
            'kind': removing ? 'removal' : 'purchase',
            'created_at': row[removing ? 'created_at' : 'received_at'],
            'revision': row['revision'] ?? 0,
            'consumed_quantity': consumed,
            'unit_price_locked': false,
            'protected':
                !removing && _demoReceiptProtected(state, row['id'] as String),
            'usage_blocked': row['usage_blocked_at'] != null,
            'can_manage': !removing && actor.role == 'OWNER',
            'can_edit_price':
                actor.role == 'OWNER' &&
                (removing ||
                    !_demoReceiptProtected(state, row['id'] as String)),
            'can_delete':
                !removing &&
                consumed == 0 &&
                !_demoReceiptHasAllocations(state, row['id'] as String) &&
                actor.role == 'OWNER',
            'can_edit_product':
                actor.role == 'OWNER' &&
                !removing &&
                consumed == 0 &&
                !_demoReceiptHasAllocations(state, row['id'] as String),
            'can_edit_category':
                !removing &&
                actor.role == 'OWNER' &&
                editableStoreCategories.contains(product['category']),
            'can_edit':
                (removing ||
                    !_demoReceiptProtected(state, row['id'] as String) ||
                    actor.role == 'OWNER' &&
                        editableStoreCategories.contains(
                          product['category'],
                        )) &&
                (actor.role == 'OWNER' ||
                    (!removing &&
                        actor.role == 'MANAGER' &&
                        await _isOwnDemoPurchase(row))),
            'total_cost': actor.role == 'OWNER' ? row['cost'] : null,
            'unit_cost':
                actor.role == 'OWNER' && !removing && row['cost'] != null
                ? row['frozen_unit_cost'] ??
                      (row['cost'] as num) / (row['quantity'] as num)
                : null,
            'actor_name': row['actor_name_snapshot'],
          }),
        );
      }
    }
    rows.sort(
      (a, b) => (b.createdAt ?? DateTime(1970)).compareTo(
        a.createdAt ?? DateTime(1970),
      ),
    );
    return rows;
  }

  Future<void> editPurchase({
    required String farmId,
    required String receiptId,
    required double quantity,
    required String unit,
    double? totalCost,
    InventoryPurchase? replacementProduct,
    String? category,
    required DateTime recordDate,
    required int expectedRevision,
    required String request,
  }) => _editStoreRecord(
    farmId: farmId,
    recordId: receiptId,
    quantity: quantity,
    unit: unit,
    totalCost: totalCost,
    replacementProduct: replacementProduct,
    category: category,
    recordDate: recordDate,
    expectedRevision: expectedRevision,
    request: request,
    removing: false,
  );

  Future<void> editRemoval({
    required String farmId,
    required String removalId,
    required double quantity,
    required String unit,
    required DateTime recordDate,
    required int expectedRevision,
    required String request,
  }) => _editStoreRecord(
    farmId: farmId,
    recordId: removalId,
    quantity: quantity,
    unit: unit,
    recordDate: recordDate,
    expectedRevision: expectedRevision,
    request: request,
    removing: true,
  );

  Future<bool> _isOwnDemoPurchase(Map<String, dynamic> row) async {
    final phone =
        (await SharedPreferences.getInstance()).getString(
          'aqualedger.demo.account-phone.v1',
        ) ??
        'demo-owner';
    if (row['entered_by'] != null) return row['entered_by'] == phone;
    final actor = await _demoActor();
    return row['actor_name_snapshot'] == actor.name &&
        row['actor_role_snapshot'] == actor.role;
  }

  Future<void> _editStoreRecord({
    required String farmId,
    required String recordId,
    required double quantity,
    required String unit,
    double? totalCost,
    InventoryPurchase? replacementProduct,
    String? category,
    required DateTime recordDate,
    required int expectedRevision,
    required String request,
    required bool removing,
  }) {
    Future<void> action() async {
      if (farmId.trim().isEmpty ||
          recordId.trim().isEmpty ||
          request.trim().isEmpty ||
          expectedRevision < 0 ||
          !quantity.isFinite ||
          quantity <= 0 ||
          quantity > 999999999 ||
          (quantity * 1000 - (quantity * 1000).round()).abs() > .00001 ||
          unit.trim().isEmpty ||
          (totalCost != null &&
              (!totalCost.isFinite ||
                  totalCost < 0 ||
                  totalCost > 999999999999.99 ||
                  (totalCost * 100 - (totalCost * 100).round()).abs() >
                      .00001))) {
        throw const FormatException(
          'Check the quantity, unit and total price.',
        );
      }
      _validateStoreDate(recordDate);
      if (category != null &&
          (removing ||
              replacementProduct != null ||
              !editableStoreCategories.contains(category))) {
        throw const FormatException('Choose a category for this purchase.');
      }
      if (replacementProduct != null) {
        replacementProduct.validate();
        if (removing ||
            replacementProduct.farmId != farmId ||
            replacementProduct.quantity != quantity ||
            replacementProduct.unit != unit) {
          throw const FormatException(
            'Check the replacement product and quantity.',
          );
        }
      }
      final params = {
        'p_request': request,
        'p_farm': farmId,
        removing ? 'p_removal' : 'p_receipt': recordId,
        'p_quantity': quantity,
        'p_unit': unit,
        if (!removing) 'p_total_cost': totalCost,
        'p_record_date': seedDate(recordDate),
        'p_expected_revision': expectedRevision,
        if (category != null)
          'p_product': {'category': category, 'category_only': true}
        else if (replacementProduct != null)
          'p_product': {
            'category': replacementProduct.category,
            'name': replacementProduct.name,
            'brand': replacementProduct.effectiveBrand,
            'feed_code': replacementProduct.effectiveFeedCode,
            'package_weight': replacementProduct.packageWeight,
            'package_unit': replacementProduct.packageUnit,
          },
      };
      if (!demo) {
        try {
          await db.rpc(
            removing ? 'edit_inventory_removal' : 'edit_inventory_purchase',
            params: params,
          );
        } on PostgrestException catch (error) {
          if (error.code == 'PGRST202') {
            throw const FormatException(
              'Store editing needs the latest database update. Please contact support.',
            );
          }
          rethrow;
        }
        return;
      }
      final actor = await _demoActor();
      final state = await _state();
      final rows = state[removing ? 'removals' : 'receipts'] as List? ?? [];
      final row = rows.where((r) => r['id'] == recordId).firstOrNull;
      final product = (state['products'] as List)
          .where((p) => p['id'] == row?['product_id'] && p['farm_id'] == farmId)
          .firstOrNull;
      if (row == null || product == null) {
        throw const FormatException('This record is not in your farm’s Store.');
      }
      if (actor.role != 'OWNER' &&
          (removing ||
              actor.role != 'MANAGER' ||
              !await _isOwnDemoPurchase(Map<String, dynamic>.from(row)))) {
        throw const FormatException('Store edit access not granted.');
      }
      if (actor.role != 'OWNER' && totalCost != null) {
        throw const FormatException('Only the farm owner can edit prices.');
      }
      if (actor.role != 'OWNER' &&
          (replacementProduct != null || category != null)) {
        throw const FormatException(
          'Only the farm owner can change product details.',
        );
      }
      final edits = state.putIfAbsent('edits', () => <dynamic>[]) as List;
      final payload = jsonEncode(params);
      final prior = edits.where((e) => e['request'] == request).firstOrNull;
      if (prior != null) {
        if (prior['payload'] != payload ||
            prior['actor'] != actor.name ||
            prior['role'] != actor.role) {
          throw const FormatException('This edit request was already used.');
        }
        return;
      }
      if ((row['revision'] as num? ?? 0) != expectedRevision) {
        throw const FormatException(
          'This record changed. Reopen it and try again.',
        );
      }
      final categoryOnly = category != null;
      final quantityInStockUnit = unit == product['unit']
          ? quantity
          : quantity * ((product['package_weight'] as num?)?.toDouble() ?? 0);
      final originalDate = StoreEditEntry({
        ...Map<String, dynamic>.from(row),
        'kind': 'purchase',
        'created_at': row['received_at'],
      }).recordDate;
      final unchangedDate =
          originalDate != null &&
          seedDate(recordDate) == seedDate(originalDate);
      if (!removing && !unchangedDate) {
        final purchaseDay = seedDate(recordDate);
        if ((state['usage'] as List).any(
          (usage) =>
              usage['activity_date'] != null &&
              (usage['activity_date'] as String).compareTo(purchaseDay) < 0 &&
              (usage['allocations'] as List).any(
                (allocation) => allocation['receipt'] == recordId,
              ),
        )) {
          throw const FormatException(
            'The purchase date cannot be later than pond usage supplied by this purchase. '
            'Correct the usage date first.',
          );
        }
      }
      if (categoryOnly &&
          !editableStoreCategories.contains(product['category'])) {
        throw const FormatException(
          'Feed and PL purchases keep their own category.',
        );
      }
      if (!removing &&
          _demoReceiptProtected(state, recordId) &&
          !(categoryOnly &&
              quantityInStockUnit == row['quantity'] &&
              unchangedDate &&
              (totalCost == null || totalCost == row['cost']))) {
        throw const FormatException(
          'This purchase contributes to a closed or nursery-transferred cycle. Its purchase details are protected; you can block remaining stock.',
        );
      }
      final activityBefore = demoActivitySnapshot(row, product: product);
      final original = (row['quantity'] as num).toDouble();
      final consumed = removing
          ? 0.0
          : _editRound(original - (row['remaining'] as num).toDouble(), 3);
      var targetProduct = product;
      if (categoryOnly && category != product['category']) {
        final products = state['products'] as List;
        targetProduct = products
            .where(
              (p) =>
                  p['farm_id'] == farmId &&
                  p['category'] == category &&
                  storeProductNameKey(p['name']) ==
                      storeProductNameKey(product['name']) &&
                  p['unit'] == product['unit'] &&
                  p['package_weight'] == product['package_weight'] &&
                  storeProductNameKey(p['package_unit'] ?? '') ==
                      storeProductNameKey(product['package_unit'] ?? ''),
            )
            .firstOrNull;
        if (targetProduct != null && targetProduct['retired_at'] != null) {
          throw const FormatException(
            'The destination pack option is retired. Restore it before moving this purchase.',
          );
        }
        if (targetProduct == null) {
          targetProduct = <String, dynamic>{
            ...Map<String, dynamic>.from(product),
            'id': const Uuid().v4(),
            'category': category,
            'selection_hidden': false,
            'retired_at': null,
            'archived_at': null,
            'out_of_stock_since': null,
          };
          products.add(targetProduct);
        }
      }
      if (replacementProduct != null) {
        if (consumed != 0 || _demoReceiptHasAllocations(state, recordId)) {
          throw const FormatException(
            'Product details can change only when this purchase is fully unused.',
          );
        }
        targetProduct = _demoReplacementProduct(state, replacementProduct);
      }
      final weight = (targetProduct['package_weight'] as num?)?.toDouble();
      if (unit != targetProduct['unit'] &&
          !(weight != null && unit == targetProduct['package_unit'])) {
        throw const FormatException('Choose a unit listed for this item.');
      }
      final target = _editRound(
        unit == targetProduct['unit'] ? quantity : quantity * weight!,
        3,
      );
      if (target <= 0 || target > 99999999999.999) {
        throw const FormatException('The quantity is too small or too large.');
      }
      final delta = _editRound(target - original, 3);
      final cachedChanges = <String, List<Map<String, dynamic>>>{};
      if (removing) {
        await _resize(state, Map<String, dynamic>.from(row), target);
        // _resize mutates its allocation list and lots; persist its scalar totals too.
        final allocations = row['allocations'] as List;
        row['quantity'] = target;
        row['cost'] = _editRound(
          allocations.fold<double>(
            0,
            (sum, a) => sum + (a['quantity'] as num) * (a['unit_cost'] as num),
          ),
          2,
        );
      } else {
        final remaining = (row['remaining'] as num).toDouble();
        if (target < consumed) {
          throw FormatException(
            'At least ${inventoryNumber(consumed)} ${product['unit']} '
            'has already been used or removed. The purchase cannot be smaller.',
          );
        }
        final cost = (row['cost'] as num?)?.toDouble();
        if ((cost == null || !cost.isFinite) && totalCost == null) {
          throw const FormatException(
            'This legacy purchase has no saved price. Contact support.',
          );
        }
        final frozenRate =
            (row['frozen_unit_cost'] as num?)?.toDouble() ??
            (cost ?? totalCost!) / original;
        final preservedCost = _editRound(frozenRate * target, 2);
        final newCost = totalCost ?? preservedCost;
        if (!newCost.isFinite || newCost > 999999999999.99) {
          throw const FormatException('Total price is too large.');
        }
        row['quantity'] = target;
        row['remaining'] = _editRound(remaining + delta, 3);
        row['cost'] = newCost;
        row['frozen_unit_cost'] = totalCost == null
            ? frozenRate
            : newCost / target;
        if (totalCost != null) {
          cachedChanges.addAll(
            await _repriceDemoReceipt(state, recordId, newCost / target),
          );
        }
      }
      if (categoryOnly && targetProduct['id'] != product['id']) {
        row['product_id'] = targetProduct['id'];
        row['previous_quantity'] = null;
        row['quantity_after'] = null;
        product['selection_hidden'] = !(state['receipts'] as List).any(
          (r) => r['product_id'] == product['id'],
        );
      } else if (targetProduct['id'] != product['id'] &&
          !_sameDemoStockGroup(product, targetProduct)) {
        _shiftDemoStockSnapshots(
          state,
          product,
          row,
          -original,
          removing: false,
        );
        final before = _demoMovedReceiptBefore(state, targetProduct, row);
        row['product_id'] = targetProduct['id'];
        row['previous_quantity'] = before;
        row['quantity_after'] = before;
        _shiftDemoStockSnapshots(
          state,
          targetProduct,
          row,
          target,
          removing: false,
        );
      } else {
        row['product_id'] = targetProduct['id'];
        _shiftDemoStockSnapshots(
          state,
          product,
          row,
          removing ? -delta : delta,
          removing: removing,
        );
      }
      row['edited_purchase_quantity'] = quantity;
      row['edited_purchase_unit'] = unit;
      if (!categoryOnly || !unchangedDate) {
        row['record_date'] = seedDate(recordDate);
      }
      row['revision'] = expectedRevision + 1;
      row['edited_at'] = DateTime.now().toUtc().toIso8601String();
      for (final p in state['products'] as List) {
        if (p['id'] != product['id'] && p['id'] != targetProduct['id']) {
          continue;
        }
        p['stock_total'] = (state['receipts'] as List)
            .where((r) => r['product_id'] == p['id'])
            .fold<double>(
              0,
              (sum, r) => sum + (r['remaining'] as num).toDouble(),
            );
      }
      edits.add({
        'request': request,
        'payload': payload,
        'actor': actor.name,
        'role': actor.role,
      });
      await _activity(
        state,
        farmId,
        removing ? 'stock_removal_edited' : 'purchase_edited',
        key: 'store_entry_edit_requests:$request',
        before: activityBefore,
        after: demoActivitySnapshot(row, product: targetProduct),
      );
      await _persistDemoStoreEdit(state, cachedChanges);
    }

    return demo ? _serialized(action) : action();
  }

  void _shiftDemoStockSnapshots(
    Map<String, dynamic> state,
    dynamic product,
    dynamic changed,
    double delta, {
    required bool removing,
  }) {
    if (delta == 0) return;
    final siblings = (state['products'] as List)
        .where(
          (p) =>
              p['farm_id'] == product['farm_id'] &&
              p['category'] == product['category'] &&
              p['id'] == product['id'] &&
              p['unit'] == product['unit'],
        )
        .map((p) => p['id'])
        .toSet();
    final changedAt = DateTime.tryParse(
      changed[removing ? 'created_at' : 'received_at'] as String? ?? '',
    );
    var passed = false;
    for (final receipt in state['receipts'] as List) {
      if (!siblings.contains(receipt['product_id'])) continue;
      if (!removing && receipt['id'] == changed['id']) {
        if (receipt['quantity_after'] != null) {
          receipt['quantity_after'] = _editRound(
            (receipt['quantity_after'] as num).toDouble() + delta,
            3,
          );
        }
        passed = true;
        continue;
      }
      final receiptAt = DateTime.tryParse(
        receipt['received_at'] as String? ?? '',
      );
      final follows = removing
          ? changedAt != null &&
                receiptAt != null &&
                receiptAt.isAfter(changedAt)
          : passed;
      if (!follows) continue;
      for (final key in ['previous_quantity', 'quantity_after']) {
        if (receipt[key] != null) {
          final shifted = _editRound(
            (receipt[key] as num).toDouble() + delta,
            3,
          );
          if (shifted < 0) {
            throw const FormatException(
              'This change would make a later stock balance negative. Correct the later entries first.',
            );
          }
          receipt[key] = shifted;
        }
      }
    }
  }

  bool _demoReceiptHasAllocations(Map<String, dynamic> state, String receipt) =>
      [state['usage'] ?? [], state['removals'] ?? []].any(
        (rows) => (rows as List).any(
          (row) => (row['allocations'] as List? ?? []).any(
            (a) => a['receipt'] == receipt && (a['quantity'] as num) > 0,
          ),
        ),
      );

  bool _sameDemoStockGroup(dynamic a, dynamic b) => a['id'] == b['id'];

  Map<String, dynamic> _demoReplacementProduct(
    Map<String, dynamic> state,
    InventoryPurchase p,
  ) {
    final name = storeProductIdentityName(
      category: p.category,
      name: formatStoreProductName(p.name),
      brand: p.effectiveBrand,
      feedCode: p.effectiveFeedCode,
    );
    final base = p.packageWeight != null && p.unit != 'L' ? 'kg' : p.unit;
    final package = p.category == 'Feed' ? 'bags' : p.packageUnit;
    if (base.trim().isEmpty ||
        base.length > 24 ||
        (p.packageWeight != null && !validStorePackageUnit(package))) {
      throw const FormatException('Choose valid stock and package units.');
    }
    final products = state['products'] as List;
    final existing = products
        .where(
          (item) =>
              item['farm_id'] == p.farmId &&
              item['category'] == p.category &&
              storeProductNameKey(item['name'] as String) ==
                  storeProductNameKey(name) &&
              item['unit'] == base &&
              item['package_weight'] == p.packageWeight &&
              storeProductNameKey(item['package_unit'] as String? ?? '') ==
                  storeProductNameKey(package ?? ''),
        )
        .firstOrNull;
    if (existing != null) {
      if (existing['retired_at'] != null) {
        throw const FormatException(
          'This pack option is retired. Restore it in Store or choose another pack option.',
        );
      }
      return Map<String, dynamic>.from(existing);
    }
    final legacy = int.tryParse(p.effectiveFeedCode ?? '');
    final item = <String, dynamic>{
      'id': const Uuid().v4(),
      'farm_id': p.farmId,
      'category': p.category,
      'name': name,
      'brand': p.category == 'Feed' ? p.effectiveBrand : null,
      'feed_code': p.category == 'Feed' ? p.effectiveFeedCode : null,
      'feed_number': legacy != null && legacy >= 1 && legacy <= 5
          ? legacy
          : null,
      'unit': base,
      'package_weight': p.packageWeight,
      'package_unit': package,
      'feed_product_id': p.category == 'Feed' ? const Uuid().v4() : null,
    };
    products.add(item);
    return item;
  }

  double? _demoMovedReceiptBefore(
    Map<String, dynamic> state,
    dynamic product,
    dynamic moved,
  ) {
    final products = {for (final p in state['products'] as List) p['id']: p};
    final receipts = state['receipts'] as List;
    // A later snapshot cannot reconstruct intervening usage and returns.
    return receipts.any(
          (r) =>
              r['id'] != moved['id'] &&
              _sameDemoStockGroup(products[r['product_id']], product),
        )
        ? null
        : 0;
  }

  Future<Map<String, List<Map<String, dynamic>>>> _repriceDemoReceipt(
    Map<String, dynamic> state,
    String receipt,
    double unitCost,
  ) async {
    final affected = <Map<String, dynamic>>[];
    for (final list in [state['usage'] ?? [], state['removals'] ?? []]) {
      for (final raw in list as List) {
        final row = raw as Map<String, dynamic>;
        var changed = false;
        for (final allocation in row['allocations'] as List? ?? []) {
          if (allocation['receipt'] != receipt) continue;
          allocation['unit_cost'] = unitCost;
          changed = true;
        }
        if (!changed) continue;
        row['cost'] = _editRound(
          (row['allocations'] as List).fold<double>(
            0,
            (sum, a) => sum + (a['quantity'] as num) * (a['unit_cost'] as num),
          ),
          2,
        );
        if (row['source'] != null) affected.add(row);
      }
    }
    if (affected.isEmpty) return {};
    final prefs = await SharedPreferences.getInstance();
    const treatmentKey = 'aqualedger.demo.applications.v1';
    final feeds = (prefs.getStringList(QuickInputRepository.feedKey) ?? [])
        .map((r) => Map<String, dynamic>.from(jsonDecode(r) as Map))
        .toList();
    final treatments = (prefs.getStringList(treatmentKey) ?? [])
        .map((r) => Map<String, dynamic>.from(jsonDecode(r) as Map))
        .toList();
    for (final usage in affected) {
      final feeding = usage['source'] == 'Feed';
      final group = (feeding ? feeds : treatments)
          .where(
            (row) => feeding
                ? row['pond_id'] == usage['pond_id'] &&
                      (row['crop_id'] == null ||
                          row['crop_id'] == usage['crop_id']) &&
                      row['feed_date'] == usage['activity_date'] &&
                      row['inventory_product_id'] == usage['product_id']
                : 'treatment:${row['id']}' == usage['key'],
          )
          .toList();
      var cumulative = 0.0, allocated = 0.0;
      for (final row in group) {
        cumulative += (row[feeding ? 'quantity_kg' : 'quantity'] as num)
            .toDouble();
        final cost = _editRound(
          (usage['cost'] as num) * cumulative / (usage['quantity'] as num),
          2,
        );
        row[feeding ? 'cost_snapshot' : 'amount'] = _editRound(
          cost - allocated,
          2,
        );
        if (feeding) {
          row['unit_price_snapshot'] = _editRound(
            (usage['cost'] as num) / (usage['quantity'] as num),
            2,
          );
        }
        allocated = cost;
      }
    }
    return {QuickInputRepository.feedKey: feeds, treatmentKey: treatments};
  }

  Future<void> _persistDemoStoreEdit(
    Map<String, dynamic> state,
    Map<String, List<Map<String, dynamic>>> lists,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final previousState = prefs.getString(InventoryRepository.demoKey);
    final previousLists = {
      for (final key in lists.keys) key: prefs.getStringList(key),
    };
    _unarchiveProductsWithStock(state);
    _refreshDemoProductLifecycle(state);
    await _finishDemoActivity(state);
    try {
      if (!await prefs.setString(
        InventoryRepository.demoKey,
        jsonEncode(_demoPersistableState(state)),
      )) {
        throw const FormatException('Could not save Store changes. Try again.');
      }
      for (final entry in lists.entries) {
        if (!await prefs.setStringList(
          entry.key,
          entry.value.map(jsonEncode).toList(),
        )) {
          throw const FormatException(
            'Could not update pond costs. Try again.',
          );
        }
      }
    } catch (_) {
      if (previousState == null) {
        await prefs.remove(InventoryRepository.demoKey);
      } else {
        await prefs.setString(InventoryRepository.demoKey, previousState);
      }
      for (final entry in previousLists.entries) {
        if (entry.value == null) {
          await prefs.remove(entry.key);
        } else {
          await prefs.setStringList(entry.key, entry.value!);
        }
      }
      rethrow;
    }
  }
}

double _editRound(double value, int decimals) =>
    double.parse(value.toStringAsFixed(decimals));
