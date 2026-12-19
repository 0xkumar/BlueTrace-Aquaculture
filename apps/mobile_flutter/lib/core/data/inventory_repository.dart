import 'dart:convert';

import '../domain/crop_feed_accounting.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../domain/store_usage.dart';
import '../domain/store_monthly_consumption.dart';
export '../domain/store_monthly_consumption.dart';
import '../domain/pond_record_entry.dart';
import '../domain/store_stock_history.dart';
import '../domain/store_edit_entry.dart';
import '../domain/store_purchase_price.dart';
import '../domain/store_purchase_package.dart';
import '../domain/store_feed_catalog.dart';
import '../domain/store_product_name.dart';
import '../domain/store_product_visibility.dart';
import '../domain/store_repeat_purchase.dart';
import '../domain/store_purchase_dependencies.dart';
import '../domain/store_purchase_availability.dart';
import '../domain/store_activity.dart';
import 'demo_store_transfers.dart';
import 'app_repository.dart';
import 'quick_input_repository.dart';
import 'seed_repository.dart';
import 'session_provider.dart';
import 'farm_local_data.dart';
import 'farm_workspace.dart';
import 'pond_preparation_repository.dart';

part 'pond_record_repository.dart';
part 'store_monthly_consumption_repository.dart';
part 'store_edit_repository.dart';
part 'store_purchase_delete_repository.dart';
part 'store_lifecycle_repository.dart';
part 'store_product_lifecycle_repository.dart';
part 'farm_reset_repository.dart';
part 'store_activity_demo.dart';

const inventoryCategories = [
  'Feed',
  'Probiotics',
  'Minerals',
  'Chemicals',
  'Supplements',
  'Other',
];
String inventoryNumber(num value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

class InventoryItem {
  InventoryItem(this.data);
  final Map<String, dynamic> data;
  String get id => data['id'];
  String get rawName => data['name'];
  String get name => formatStoreProductName(rawName);
  String get category => data['category'];
  String? get feedCode =>
      (data['feed_code'] ?? data['feed_number'])?.toString();
  String get unit => data['unit'];
  String? get feedProductId => data['feed_product_id'];
  double? get packageWeight => (data['package_weight'] as num?)?.toDouble();
  String get packageUnit => data['package_unit'] ?? 'units';
  double get total => (data['total'] as num).toDouble();
  double get purchasedTotal =>
      (data['purchased_total'] as num? ?? data['total'] as num).toDouble();
  double get remaining => (data['remaining'] as num).toDouble();
  double get available => (data['available'] as num?)?.toDouble() ?? remaining;
  double get blocked => (data['blocked'] as num?)?.toDouble() ?? 0;
  bool get isRetired => data['retired_at'] != null;
  bool get isSelectable => storeProductSelectable(data);
  String get variantLabel => [
    name,
    if (packageWeight != null) '${inventoryNumber(packageWeight!)} $unit',
    if (packageWeight != null) storePackageTypes[packageUnit] ?? packageUnit,
  ].join(' · ');
  // A missing value means pricing is unavailable or permission is restricted;
  // it must not be presented as a zero-cost product.
  double? get remainingValue {
    final value = (data['remaining_value'] as num?)?.toDouble();
    return value != null && value.isFinite && value >= 0 ? value : null;
  }

  DateTime? get archivedAt =>
      DateTime.tryParse(data['archived_at'] as String? ?? '');
  String? get archivedBy => data['archived_by'] as String?;
  // Older servers omit archive metadata. A returned or restocked item must
  // always remain available, even if a cached archive flag is stale.
  bool get isArchived => archivedAt != null && remaining == 0;
  String quantityLabel(num quantity) =>
      '${inventoryNumber(quantity)} $unit${packageWeight == null ? '' : ' · ${inventoryNumber(quantity / packageWeight!)} $packageUnit'}';
}

class InventoryPurchase {
  InventoryPurchase({
    required this.farmId,
    required this.category,
    required this.name,
    this.brand,
    this.feedNumber,
    this.feedCode,
    this.recordDate,
    required this.quantity,
    required this.unit,
    this.packageWeight,
    String? packageUnit,
    required this.price,
  }) : packageUnit = packageUnit == null
           ? null
           : normalizedStoreProductName(packageUnit);
  final String farmId, category, name, unit;
  final String? brand, packageUnit, feedCode;
  final DateTime? recordDate;
  String? get effectiveFeedCode => feedCode ?? feedNumber?.toString();
  String? get effectiveBrand => brand == null
      ? null
      : (feedCode != null || recordDate != null)
      ? canonicalStoreBrand(brand!)
      : brand;
  final int? feedNumber;
  final double quantity, price;
  final double? packageWeight;
  double get kilograms => packageWeight != null && !['kg', 'L'].contains(unit)
      ? double.parse(
          convertedStorePurchaseBaseQuantity(
            quantity: inventoryNumber(quantity),
            packageWeight: inventoryNumber(packageWeight!),
          ),
        )
      : quantity;
  double get cost => category == 'Feed'
      ? double.parse(
          calculatedStorePurchaseTotal(
            quantity: inventoryNumber(quantity),
            unitPrice: price.toStringAsFixed(2),
            divisor: unit == 'kg' ? inventoryNumber(packageWeight!) : '1',
          ),
        )
      : price;
  Map<String, dynamic> params(String request) => {
    'p_request': request,
    'p_farm': farmId,
    'p_category': category,
    'p_name': category == 'Feed' ? name : formatStoreProductName(name),
    'p_brand': effectiveBrand,
    'p_feed_number': feedNumber,
    'p_quantity': quantity,
    'p_unit': unit,
    'p_package_weight': packageWeight,
    'p_package_unit': packageUnit,
    'p_price': price,
    if (recordDate != null || feedCode != null) ...{
      'p_feed_code': effectiveFeedCode,
      'p_record_date': seedDate(recordDate ?? DateTime.now()),
    },
  };
  void validate() {
    if (!inventoryCategories.contains(category) ||
        name.trim().isEmpty ||
        name.trim().length > 120 ||
        !quantity.isFinite ||
        quantity <= 0 ||
        quantity > 999999999 ||
        (quantity * 1000 - (quantity * 1000).round()).abs() > .00001 ||
        !price.isFinite ||
        price < 0 ||
        price > 999999999999.99 ||
        (price * 100 - (price * 100).round()).abs() > .00001 ||
        unit.trim().isEmpty ||
        (packageWeight != null &&
            packageUnit != null &&
            !validStorePackageUnit(packageUnit)) ||
        (packageWeight != null &&
            (!packageWeight!.isFinite ||
                packageWeight! <= 0 ||
                (packageWeight! * 1000 - (packageWeight! * 1000).round())
                        .abs() >
                    .00001)) ||
        (category == 'Feed' &&
            ((brand?.trim().isEmpty ?? true) ||
                (feedCode == null
                    ? feedNumber == null || feedNumber! < 1 || feedNumber! > 5
                    : feedCode!.trim().isEmpty ||
                          feedCode!.length > 32 ||
                          brand!.trim().length + feedCode!.length + 8 > 120 ||
                          RegExp(r'[\x00-\x1F\x7F]').hasMatch(feedCode!) ||
                          [
                            'enter manually',
                            '__manual__',
                          ].contains(feedCode!.trim().toLowerCase())) ||
                packageWeight == null ||
                packageWeight! > 999999999 ||
                !['bags', 'kg'].contains(unit))) ||
        (['Probiotics', 'Minerals'].contains(category) &&
            unit != 'L' &&
            packageWeight == null)) {
      throw const FormatException(
        'Check the product, quantity, package weight and price.',
      );
    }
  }
}

final inventoryRepositoryProvider = Provider((ref) {
  ref.watch(authUserIdProvider);
  return InventoryRepository();
});
final inventoryStockProvider = FutureProvider.autoDispose
    .family<List<InventoryItem>, String>(
      (ref, farm) => ref.watch(inventoryRepositoryProvider).stock(farm),
    );
final inventoryPondUsageProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>(
      (ref, farm) => ref.watch(inventoryRepositoryProvider).pondUsage(farm),
    );

final storeStockHistoryProvider = FutureProvider.autoDispose
    .family<List<StoreStockAddition>, String>(
      (ref, farm) => ref.watch(inventoryRepositoryProvider).stockHistory(farm),
    );

final storeSavedProductsProvider = FutureProvider.autoDispose
    .family<List<StoreRepeatPurchase>, String>((ref, farm) async {
      final history = ref.watch(storeStockHistoryProvider(farm).future);
      final stock = ref.watch(inventoryStockProvider(farm).future);
      return storeFarmProducts(await history, (await stock).map((p) => p.data));
    });

final storeAccessProvider = FutureProvider.autoDispose
    .family<StoreAccess, String>(
      (ref, farm) => ref.watch(inventoryRepositoryProvider).storeAccess(farm),
    );
final inventoryCropUsageProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>(
      (ref, crop) => ref.watch(inventoryRepositoryProvider).cropUsage(crop),
    );

final storeCropReportProvider = FutureProvider.autoDispose
    .family<StoreCropReport, String>(
      (ref, crop) => ref.watch(inventoryRepositoryProvider).cropReport(crop),
    );

final storeBatchUsageProvider = FutureProvider.autoDispose
    .family<List<StoreUsageBatch>, String>(
      (ref, farm) async => StoreUsageBatch.group(
        await ref.watch(inventoryRepositoryProvider).batchUsage(farm),
      ),
    );

class InventoryRepository {
  InventoryRepository({bool? demo, this.client})
    : demo = demo ?? AppConfig.demoMode;
  final bool demo;
  final SupabaseClient? client;
  SupabaseClient get db => client ?? Supabase.instance.client;
  static const demoKey = 'aqualedger.demo.inventory.v1';
  static Future<void>? _demoWrites;
  Future<T> _serialized<T>(Future<T> Function() action) async {
    while (_demoWrites != null) {
      await _demoWrites;
    }
    final gate = Completer<void>();
    _demoWrites = gate.future;
    try {
      return await action();
    } finally {
      _demoWrites = null;
      gate.complete();
    }
  }

  Future<void> purchase(InventoryPurchase p, String request) =>
      demo ? _serialized(() => _purchase(p, request)) : _purchase(p, request);

  Future<({String name, String role})> _demoActor() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = prefs.getString('aqualedger.demo.account-phone.v1');
    final role = phone == null
        ? null
        : prefs.getString(
            'aqualedger.demo.role.${phone.replaceAll('+', '')}.v1',
          );
    return (
      name: prefs.getString('aqualedger.demo.farmer-name.v1') ?? 'Farmer',
      role: role?.toUpperCase() == 'MANAGER'
          ? 'MANAGER'
          : role?.toUpperCase() == 'WORKER'
          ? 'WORKER'
          : 'OWNER',
    );
  }

  Future<StoreAccess> storeAccess(String farm) async {
    if (demo) {
      final actor = await _demoActor();
      return StoreAccess(
        canAdd: actor.role != 'WORKER',
        canRemove: actor.role == 'OWNER',
      );
    }
    final row = Map<String, dynamic>.from(
      await db.rpc('get_store_access', params: {'p_farm': farm}) as Map,
    );
    return StoreAccess(
      canAdd: row['can_add'] == true,
      canRemove: row['can_remove'] == true,
    );
  }

  Future<void> setProductArchived({
    required String farmId,
    required String productId,
    required bool archived,
  }) {
    Future<void> action() async {
      if (farmId.trim().isEmpty || productId.trim().isEmpty) {
        throw const FormatException('Choose a product from this farm’s Store.');
      }
      if (!demo) {
        try {
          await db.rpc(
            'set_inventory_product_archived',
            params: {
              'p_farm': farmId,
              'p_product': productId,
              'p_archived': archived,
            },
          );
        } on PostgrestException catch (error) {
          if (error.code == 'PGRST202') {
            throw const FormatException(
              'Stock archiving needs the latest database update. Please contact support.',
            );
          }
          rethrow;
        }
        return;
      }
      if (!(await storeAccess(farmId)).canAdd) {
        throw const FormatException('Store write access not granted.');
      }
      final state = await _state();
      final item = (state['products'] as List)
          .where((item) => item['id'] == productId && item['farm_id'] == farmId)
          .firstOrNull;
      if (item == null) {
        throw const FormatException(
          'This product is not in your farm’s Store.',
        );
      }
      final available = (state['receipts'] as List)
          .where((receipt) => receipt['product_id'] == productId)
          .fold<double>(
            0,
            (sum, receipt) => sum + (receipt['remaining'] as num).toDouble(),
          );
      if (archived && available != 0) {
        throw const FormatException(
          'Only out-of-stock products can be archived.',
        );
      }
      final activityBefore = demoActivitySnapshot(item, variant: true);
      final wasArchived = item['archived_at'] != null;
      if (archived) {
        if (item['archived_at'] != null) return;
        final prefs = await SharedPreferences.getInstance();
        item['archived_at'] = DateTime.now().toUtc().toIso8601String();
        item['archived_by'] =
            prefs.getString('aqualedger.demo.account-phone.v1') ?? 'demo-owner';
      } else {
        item['archived_at'] = null;
        item['archived_by'] = null;
      }
      if (wasArchived != archived) {
        await _activity(
          state,
          farmId,
          archived ? 'product_archived' : 'product_restored',
          before: activityBefore,
          after: demoActivitySnapshot(item, variant: true),
        );
      }
      await _write(state);
    }

    return demo ? _serialized(action) : action();
  }

  Future<List<StoreStockAddition>> stockHistory(String farm) async {
    if (!demo) {
      const pageSize = 100;
      final rows = <Map<String, dynamic>>[];
      while (true) {
        final page = _rows(
          await db.rpc(
            'get_store_stock_history',
            params: {
              'p_farm': farm,
              'p_offset': rows.length,
              'p_limit': pageSize,
            },
          ),
        );
        rows.addAll(page);
        if (page.length < pageSize) break;
      }
      // A new addition can shift an offset boundary while pages are loading.
      // Receipts are retained, so deduplicate repeated boundary rows by identity.
      final ids = <String>{};
      return [
        for (final row in rows)
          if (ids.add(row['id'] as String)) StoreStockAddition(row),
      ];
    }
    final state = await _state();
    final products = {
      for (final p in _rows(
        state['products'],
      ).where((p) => p['farm_id'] == farm))
        p['id']: p,
    };
    final rows = _rows(state['receipts'])
        .where((r) => products.containsKey(r['product_id']))
        .map(
          (r) => StoreStockAddition({
            ...products[r['product_id']]!,
            ...r,
            ..._demoPurchaseInput(r),
            'actor_name': r['actor_name_snapshot'],
            'actor_role': r['actor_role_snapshot'],
          }),
        )
        .toList();
    rows.sort((a, b) {
      final date = (b.addedAt ?? DateTime(1970)).compareTo(
        a.addedAt ?? DateTime(1970),
      );
      return date == 0 ? b.id.compareTo(a.id) : date;
    });
    return rows;
  }

  Map<String, dynamic> _demoPurchaseInput(Map<String, dynamic> receipt) {
    if (receipt['edited_purchase_quantity'] != null) {
      return {
        'purchase_quantity': receipt['edited_purchase_quantity'],
        'purchase_unit': receipt['edited_purchase_unit'],
      };
    }
    final raw = receipt['payload'];
    if (raw is! String) return const {};
    try {
      final payload = jsonDecode(raw);
      if (payload is! Map) return const {};
      return {
        'purchase_quantity': payload['p_quantity'],
        'purchase_unit': payload['p_unit'],
      };
    } on FormatException {
      return const {};
    }
  }

  Future<void> removeStock({
    required String farmId,
    required String productId,
    required double quantity,
    required String unit,
    required String request,
    DateTime? recordDate,
  }) {
    Future<void> action() async {
      if (!quantity.isFinite ||
          quantity <= 0 ||
          quantity > 999999999 ||
          (quantity * 1000 - (quantity * 1000).round()).abs() > .00001) {
        throw const FormatException(
          'Enter a quantity greater than zero, with up to 3 decimal places.',
        );
      }
      if (!demo) {
        try {
          await db.rpc(
            recordDate == null
                ? 'remove_inventory_stock'
                : 'remove_inventory_stock_dated',
            params: {
              'p_request': request,
              'p_farm': farmId,
              'p_product': productId,
              'p_quantity': quantity,
              'p_unit': unit,
              if (recordDate != null) 'p_record_date': seedDate(recordDate),
            },
          );
        } on PostgrestException catch (e) {
          if (e.code == 'PGRST202') {
            throw const FormatException(
              'Stock removal needs the latest database update. Please contact support.',
            );
          }
          rethrow;
        }
        return;
      }
      if ((await _demoActor()).role != 'OWNER') {
        throw const FormatException('Only the farm owner can remove stock.');
      }
      final s = await _state();
      final removals = s.putIfAbsent('removals', () => <dynamic>[]) as List;
      _validateStoreDate(recordDate);
      final payload = jsonEncode([
        farmId,
        productId,
        quantity,
        unit,
        if (recordDate != null) seedDate(recordDate),
      ]);
      final old = removals.where((r) => r['id'] == request).firstOrNull;
      if (old != null) {
        if (old['payload'] != payload) {
          throw const FormatException(
            'This removal was already saved with different details. Use a new request to make another removal.',
          );
        }
        return;
      }
      final item = _rows(s['products'])
          .where((p) => p['id'] == productId && p['farm_id'] == farmId)
          .firstOrNull;
      if (item == null) {
        throw const FormatException(
          'This item is not in your farm’s Store. Select an available item.',
        );
      }
      final w = (item['package_weight'] as num?)?.toDouble();
      if (unit != item['unit'] &&
          !(w != null && unit == item['package_unit'])) {
        throw const FormatException('Choose a unit listed for this item.');
      }
      final total = double.parse(
        (unit == item['unit'] ? quantity : quantity * w!).toStringAsFixed(3),
      );
      if (total <= 0) {
        throw const FormatException(
          'The quantity is too small. Enter at least 0.001 of the stock unit.',
        );
      }
      final receipts = _rows(
        s['receipts'],
      ).where((r) => r['product_id'] == productId);
      final available = receipts.fold<double>(
        0,
        (a, r) => a + (r['remaining'] as num).toDouble(),
      );
      if (total > available + .0000001) {
        final p = InventoryItem({...item, 'total': 0, 'remaining': available});
        throw FormatException(
          'Only ${p.quantityLabel(available)} of ${p.name} is available. Enter a smaller quantity.',
        );
      }
      final ledger = {
        'id': request,
        'product_id': productId,
        'payload': payload,
        'quantity': 0.0,
        'allocations': <dynamic>[],
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'actor_name_snapshot': (await _demoActor()).name,
        'actor_role_snapshot': 'OWNER',
        if (recordDate != null) 'record_date': seedDate(recordDate),
      };
      await _resize(s, ledger, total);
      removals.add(ledger);
      await _activity(
        s,
        farmId,
        'stock_removed',
        key: 'inventory_removals:$request',
        after: demoActivitySnapshot(ledger, product: item),
      );
      await _write(s);
    }

    return demo ? _serialized(action) : action();
  }

  Future<void> saveFeed({
    required QuickPond pond,
    required DateTime date,
    required String? productId,
    required String? inventoryProductId,
    required List<double?> sessions,
    required double total,
    required String feedingTime,
    required String notes,
  }) => demo
      ? _serialized(
          () => _saveFeed(
            pond: pond,
            date: date,
            productId: productId,
            inventoryProductId: inventoryProductId,
            sessions: sessions,
            total: total,
            feedingTime: feedingTime,
            notes: notes,
          ),
        )
      : _saveFeed(
          pond: pond,
          date: date,
          productId: productId,
          inventoryProductId: inventoryProductId,
          sessions: sessions,
          total: total,
          feedingTime: feedingTime,
          notes: notes,
        );

  Future<void> treatment({
    required String request,
    required QuickPond pond,
    required DateTime date,
    required InventoryItem item,
    required double quantity,
  }) => demo
      ? _serialized(
          () => _treatment(
            request: request,
            pond: pond,
            date: date,
            item: item,
            quantity: quantity,
          ),
        )
      : _treatment(
          request: request,
          pond: pond,
          date: date,
          item: item,
          quantity: quantity,
        );

  Future<String> saveManualFeed({
    required QuickPond pond,
    required DateTime date,
    required String brand,
    required int feedSize,
    required double pricePerKg,
    required List<double?> sessions,
    required double total,
    required String feedingTime,
    required String notes,
  }) {
    Future<String> action() async {
      if (brand.trim().isEmpty ||
          brand.trim().length > 120 ||
          feedSize < 1 ||
          feedSize > 5 ||
          !pricePerKg.isFinite ||
          pricePerKg < 0 ||
          pricePerKg > 9999999999.99 ||
          (pricePerKg * 100 - (pricePerKg * 100).round()).abs() > .00001) {
        throw const FormatException(
          'Enter a brand, feed size and valid price per kg.',
        );
      }
      if (!demo) {
        try {
          return await db.rpc(
                'save_manual_feed_record',
                params: {
                  'p_pond_id': pond.id,
                  'p_feed_date': seedDate(date),
                  'p_brand': brand.trim(),
                  'p_feed_size': feedSize,
                  'p_price_per_kg': pricePerKg,
                  'p_sessions': sessions.map((v) => v ?? 0).toList(),
                  'p_total': total,
                  'p_feeding_time': feedingTime,
                  'p_notes': notes,
                },
              )
              as String;
        } on PostgrestException catch (e) {
          if (e.code == 'PGRST202') {
            throw const FormatException(
              'Manual feed needs a backend update. Please contact support.',
            );
          }
          rethrow;
        }
      }
      final id = 'manual:${brand.trim()}:$feedSize';
      await _saveFeed(
        pond: pond,
        date: date,
        productId: id,
        inventoryProductId: null,
        sessions: sessions,
        total: total,
        feedingTime: feedingTime,
        notes: notes,
      );
      final prefs = await SharedPreferences.getInstance();
      final rows = (prefs.getStringList(QuickInputRepository.feedKey) ?? [])
          .map((r) => Map<String, dynamic>.from(jsonDecode(r)))
          .toList();
      for (final row in rows.where(
        (r) => r['pond_id'] == pond.id && r['feed_date'] == seedDate(date),
      )) {
        row['feed_products'] = {
          'brand': brand.trim(),
          'product_name': 'Feed $feedSize (manual)',
          'stage': 'FARMER_MANUAL',
        };
        row['unit_price_snapshot'] = pricePerKg;
        row['cost_snapshot'] = double.parse(
          ((row['quantity_kg'] as num) * pricePerKg).toStringAsFixed(2),
        );
      }
      await prefs.setStringList(
        QuickInputRepository.feedKey,
        rows.map(jsonEncode).toList(),
      );
      return id;
    }

    return demo ? _serialized(action) : action();
  }

  Future<String> saveNamedFeed({
    required QuickPond pond,
    required DateTime date,
    required String feedName,
    required List<double?> sessions,
    required double total,
    required String feedingTime,
    required String notes,
  }) {
    Future<String> action() async {
      final name = feedName.trim();
      if (name.isEmpty || name.length > 120) {
        throw const FormatException(
          'Enter the Feed Name (up to 120 characters).',
        );
      }
      if (!demo) {
        try {
          return await db.rpc(
                'save_named_feed_record',
                params: {
                  'p_pond_id': pond.id,
                  'p_feed_date': seedDate(date),
                  'p_feed_name': name,
                  'p_sessions': sessions.map((v) => v ?? 0).toList(),
                  'p_total': total,
                  'p_feeding_time': feedingTime,
                  'p_notes': notes.trim(),
                },
              )
              as String;
        } on PostgrestException catch (e) {
          if (e.code == 'PGRST202') {
            throw const FormatException(
              'Manual feed was not saved. Apply the simple manual-feed backend update and try again.',
            );
          }
          rethrow;
        }
      }
      final before = await QuickInputRepository(
        demo: true,
      ).feedDay(pond.id, date);
      final previous = before.rows.firstOrNull;
      final product = previous?['feed_products'];
      final previousName = product is Map
          ? [
              product['brand'] as String? ?? '',
              product['stage'] == 'FARMER_MANUAL'
                  ? (product['product_name'] as String? ?? '').replaceFirst(
                      RegExp(r'\s*\(manual\)$'),
                      '',
                    )
                  : product['product_name'] as String? ?? '',
            ].where((s) => s.trim().isNotEmpty).join(' ').trim()
          : '';
      final price =
          previousName == name &&
              product is Map &&
              (product['stage'] == 'FARMER_MANUAL' ||
                  product['stage'] == 'FARMER_MANUAL_NAME')
          ? (previous?['unit_price_snapshot'] as num?)?.toDouble()
          : null;
      final id = 'manual-name:$name';
      await _saveFeed(
        pond: pond,
        date: date,
        productId: id,
        inventoryProductId: null,
        sessions: sessions,
        total: total,
        feedingTime: feedingTime,
        notes: notes,
      );
      final prefs = await SharedPreferences.getInstance();
      final rows = (prefs.getStringList(QuickInputRepository.feedKey) ?? [])
          .map((r) => Map<String, dynamic>.from(jsonDecode(r)))
          .toList();
      for (final row in rows.where(
        (r) => r['pond_id'] == pond.id && r['feed_date'] == seedDate(date),
      )) {
        row['feed_products'] = {
          'brand': '',
          'product_name': name,
          'stage': 'FARMER_MANUAL_NAME',
        };
        row['unit_price_snapshot'] = price;
        row['cost_snapshot'] = price == null
            ? null
            : double.parse(
                ((row['quantity_kg'] as num) * price).toStringAsFixed(2),
              );
      }
      await prefs.setStringList(
        QuickInputRepository.feedKey,
        rows.map(jsonEncode).toList(),
      );
      return id;
    }

    return demo ? _serialized(action) : action();
  }

  Future<Map<String, dynamic>> _state() async {
    final prefs = await SharedPreferences.getInstance();
    final state = Map<String, dynamic>.from(
      jsonDecode(
            prefs.getString(demoKey) ??
                '{"products":[],"receipts":[],"usage":[]}',
          )
          as Map,
    );
    final cycles = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
        .map((raw) => jsonDecode(raw) as Map)
        .toList();
    final ponds = (prefs.getStringList(QuickInputRepository.pondsKey) ?? [])
        .map((raw) => jsonDecode(raw) as Map)
        .toList();
    final transfers =
        (prefs.getStringList('aqualedger.demo.nursery_transfers.v1') ?? [])
            .map((raw) => jsonDecode(raw) as Map)
            .toList();
    for (final usage in state['usage'] as List? ?? []) {
      final cycle = cycles
          .where(
            (c) =>
                c['id'] == usage['crop_id'] ||
                '${c['pond_id']}:${c['stocking_date']}' == usage['crop_id'],
          )
          .firstOrNull;
      final pond = ponds.where((p) => p['id'] == usage['pond_id']).firstOrNull;
      final closed = cycle != null
          ? cycle['closed_at'] != null
          : pond != null &&
                (pond['status'] == 'CLOSED' ||
                    '${pond['id']}:${pond['stocking_date']}' !=
                            usage['crop_id'] &&
                        pond['current_crop_id'] != usage['crop_id']);
      usage['closed'] = closed;
      usage['protected'] =
          closed ||
          transfers.any(
            (t) =>
                t['source_crop_id'] == (cycle?['id'] ?? usage['crop_id']) ||
                t['destination_crop_id'] == (cycle?['id'] ?? usage['crop_id']),
          );
    }
    const lifecycleKey = 'aqualedger.store-product-lifecycle-start.v1';
    var baseline = prefs.getString(lifecycleKey);
    if (baseline == null) {
      baseline = DateTime.now().toUtc().toIso8601String();
      await prefs.setString(lifecycleKey, baseline);
    }
    _refreshDemoProductLifecycle(state, baseline: baseline);
    return state;
  }

  void _unarchiveProductsWithStock(Map<String, dynamic> state) {
    final available = <String, double>{};
    for (final receipt in state['receipts'] as List) {
      final product = receipt['product_id'] as String;
      available[product] =
          (available[product] ?? 0) + (receipt['remaining'] as num).toDouble();
    }
    for (final product in state['products'] as List) {
      if ((available[product['id']] ?? 0) <= 0 ||
          product['archived_at'] == null) {
        continue;
      }
      final activityBefore = demoActivitySnapshot(product, variant: true);
      product['archived_at'] = null;
      product['archived_by'] = null;
      (state.putIfAbsent('_store_restores', () => <dynamic>[]) as List).add({
        'farm': product['farm_id'],
        'key': 'product-restore:${const Uuid().v4()}',
        'before': activityBefore,
        'after': demoActivitySnapshot(product, variant: true),
        'at': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  Future<void> _write(Map<String, dynamic> s) async {
    _refreshDemoProductLifecycle(s);
    _unarchiveProductsWithStock(s);
    await _finishDemoActivity(s);
    if (!await (await SharedPreferences.getInstance()).setString(
      demoKey,
      jsonEncode(_demoPersistableState(s)),
    )) {
      throw const FormatException('Could not save Store changes. Try again.');
    }
  }

  Map<String, dynamic> _demoPersistableState(Map<String, dynamic> state) => {
    ...state,
    'usage': [
      for (final row in state['usage'] as List? ?? [])
        {
          for (final key in (row as Map).keys)
            if (key != 'closed' && key != 'protected') key: row[key],
        },
    ],
  };

  static List<Map<String, dynamic>> _rows(dynamic value) =>
      (value as List).map((v) => Map<String, dynamic>.from(v as Map)).toList();
  Future<List<InventoryItem>> stock(String farm) async {
    if (!demo) {
      return _rows(
        await db.rpc('get_inventory_stock', params: {'p_farm': farm}),
      ).map(InventoryItem.new).toList();
    }
    final s = await _state();
    final canViewPrices = (await _demoActor()).role == 'OWNER';
    return _rows(s['products']).where((p) => p['farm_id'] == farm).map((p) {
      final receipts = _rows(
        s['receipts'],
      ).where((r) => r['product_id'] == p['id']).toList();
      final remaining = receipts.fold<double>(
        0,
        (a, r) => a + (r['remaining'] as num).toDouble(),
      );
      final baseline = (p['stock_total'] as num? ?? remaining).toDouble();
      return InventoryItem({
        ...p,
        'total': baseline > remaining ? baseline : remaining,
        'purchased_total': receipts.fold<double>(
          0,
          (a, r) => a + (r['quantity'] as num).toDouble(),
        ),
        'has_purchases': receipts.isNotEmpty,
        'remaining': remaining,
        'available': receipts
            .where((r) => r['usage_blocked_at'] == null)
            .fold<double>(
              0,
              (sum, r) => sum + (r['remaining'] as num).toDouble(),
            ),
        'blocked': receipts
            .where((r) => r['usage_blocked_at'] != null)
            .fold<double>(
              0,
              (sum, r) => sum + (r['remaining'] as num).toDouble(),
            ),
        'remaining_value': canViewPrices ? _demoRemainingValue(receipts) : null,
      });
    }).toList();
  }

  double? _demoRemainingValue(List<Map<String, dynamic>> receipts) {
    var value = 0.0;
    for (final receipt in receipts) {
      final remaining = (receipt['remaining'] as num).toDouble();
      if (remaining == 0) continue;
      final quantity = (receipt['quantity'] as num?)?.toDouble();
      final cost = (receipt['cost'] as num?)?.toDouble();
      if (!remaining.isFinite ||
          remaining < 0 ||
          quantity == null ||
          !quantity.isFinite ||
          quantity <= 0 ||
          remaining > quantity ||
          cost == null ||
          !cost.isFinite ||
          cost < 0) {
        return null;
      }
      final frozen = (receipt['frozen_unit_cost'] as num?)?.toDouble();
      value += remaining * (frozen ?? cost / quantity);
    }
    return value.isFinite ? value : null;
  }

  void _validateStoreDate(DateTime? date) {
    if (date == null) return;
    final now = DateTime.now().toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    if (date.isBefore(DateTime(2000)) ||
        seedDate(date).compareTo(seedDate(now)) > 0) {
      throw const FormatException('Choose a Store date up to today.');
    }
  }

  Future<void> _validateLivePurchaseDates(
    String farm,
    Iterable<({String productId, DateTime date, double quantity})> requests,
  ) async {
    final list = requests.toList();
    final today = seedDate(
      DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)),
    );
    // Store purchases cannot have future dates. Historical days also need this
    // preflight on servers awaiting the authoritative allocation-date upgrade.
    if (list.any((row) => seedDate(row.date).compareTo(today) < 0)) {
      validateStorePurchaseDates(await stockHistory(farm), list);
    }
  }

  String? _demoReceiptPurchaseDay(Map receipt) {
    final explicit = receipt['record_date'] as String?;
    if (explicit != null) return explicit;
    final added = DateTime.tryParse(receipt['received_at'] as String? ?? '');
    return added == null
        ? null
        : seedDate(added.toUtc().add(const Duration(hours: 5, minutes: 30)));
  }

  Future<void> _purchase(InventoryPurchase p, String request) async {
    await assertDemoFarmActive(p.farmId);
    p.validate();
    _validateStoreDate(p.recordDate);
    if (!demo) {
      await db.rpc(
        p.recordDate != null || p.feedCode != null
            ? 'add_store_purchase'
            : 'add_inventory_purchase',
        params: p.params(request),
      );
      return;
    }
    final actor = await _demoActor();
    if (actor.role == 'WORKER') {
      throw const FormatException('Store write access not granted.');
    }
    final s = await _state();
    final payload = jsonEncode(p.params(request));
    final receipts = s['receipts'] as List;
    final old = receipts.where((r) => r['id'] == request).firstOrNull;
    if ((s['purchase_deletions'] as List? ?? []).any(
      (entry) => entry['entry_id'] == request,
    )) {
      throw const FormatException(
        'This purchase was deleted. Start a new purchase to add it again.',
      );
    }
    if (old != null) {
      if (old['payload'] != payload) {
        throw const FormatException('Purchase request already used.');
      }
      return;
    }
    final products = s['products'] as List;
    final name = storeProductIdentityName(
      category: p.category,
      name: formatStoreProductName(p.name),
      brand: p.effectiveBrand,
      feedCode: p.effectiveFeedCode,
    );
    final packageUnit = p.category == 'Feed' ? 'bags' : p.packageUnit;
    final unit = p.packageWeight == null || p.unit == 'L' ? p.unit : 'kg';
    var item = products
        .where(
          (r) =>
              r['farm_id'] == p.farmId &&
              r['category'] == p.category &&
              storeProductNameKey(r['name'] as String) ==
                  storeProductNameKey(name) &&
              r['unit'] == unit &&
              r['package_weight'] == p.packageWeight &&
              storeProductNameKey(r['package_unit'] as String? ?? '') ==
                  storeProductNameKey(packageUnit ?? ''),
        )
        .firstOrNull;
    if (item == null) {
      item = {
        'id': const Uuid().v4(),
        'farm_id': p.farmId,
        'category': p.category,
        'name': name,
        'brand': p.effectiveBrand,
        'feed_number': p.feedNumber,
        if (p.feedCode != null) 'feed_code': p.feedCode,
        'feed_product_id': p.category == 'Feed' ? const Uuid().v4() : null,
        'unit': unit,
        'package_weight': p.packageWeight,
        'package_unit': packageUnit,
      };
      products.add(item);
    }
    if (item['retired_at'] != null) {
      throw const FormatException(
        'This pack option is retired. Restore it in Store or choose another pack option.',
      );
    }
    final siblingIds = products
        .where(
          (r) =>
              r['farm_id'] == p.farmId &&
              r['category'] == p.category &&
              r['id'] == item['id'] &&
              r['unit'] == unit,
        )
        .map((r) => r['id'])
        .toSet();
    final before = receipts
        .where((r) => siblingIds.contains(r['product_id']))
        .fold<double>(0, (sum, r) => sum + (r['remaining'] as num).toDouble());
    receipts.add({
      'id': request,
      'product_id': item['id'],
      'quantity': p.kilograms,
      'remaining': p.kilograms,
      'previous_quantity': before,
      'quantity_after': before + p.kilograms,
      'received_at': DateTime.now().toUtc().toIso8601String(),
      if (p.recordDate != null) 'record_date': seedDate(p.recordDate!),
      'actor_name_snapshot': actor.name,
      'actor_role_snapshot': actor.role,
      'entered_by':
          (await SharedPreferences.getInstance()).getString(
            'aqualedger.demo.account-phone.v1',
          ) ??
          'demo-owner',
      'cost': double.parse(p.cost.toStringAsFixed(2)),
      'payload': payload,
    });
    for (final sibling in products.where(
      (r) =>
          r['farm_id'] == p.farmId &&
          r['category'] == p.category &&
          storeProductNameKey(r['name'] as String) ==
              storeProductNameKey(name) &&
          r['unit'] == unit,
    )) {
      sibling['stock_total'] = receipts
          .where((r) => r['product_id'] == sibling['id'])
          .fold<double>(
            0,
            (sum, r) => sum + (r['remaining'] as num).toDouble(),
          );
    }
    await _activity(
      s,
      p.farmId,
      'purchase_added',
      key: 'inventory_receipts:$request',
      after: demoActivitySnapshot(receipts.last as Map, product: item),
    );
    await _write(s);
  }

  Future<void> _assertDemoActivityAllowed(Map<String, dynamic> usage) async {
    final cropId = usage['crop_id'];
    if (cropId == null) return; // Store removals and unstocked preparation.
    final prefs = await SharedPreferences.getInstance();
    final cycles = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
        .map((raw) => jsonDecode(raw) as Map);
    final cycle = cycles
        .where(
          (c) =>
              c['id'] == cropId ||
              '${c['pond_id']}:${c['stocking_date']}' == cropId,
        )
        .firstOrNull;
    final ponds = (prefs.getStringList(QuickInputRepository.pondsKey) ?? [])
        .map((raw) => jsonDecode(raw) as Map);
    final pond = ponds.where((p) => p['id'] == usage['pond_id']).firstOrNull;
    final closed = cycle != null
        ? cycle['closed_at'] != null
        : pond != null &&
              (pond['status'] == 'CLOSED' ||
                  '${pond['id']}:${pond['stocking_date']}' != cropId &&
                      pond['current_crop_id'] != cropId);
    final transfers =
        (prefs.getStringList('aqualedger.demo.nursery_transfers.v1') ?? []).map(
          (raw) => jsonDecode(raw) as Map,
        );
    final day = usage['activity_date'] as String?;
    final historical = transfers.any(
      (t) =>
          t['source_crop_id'] == (cycle?['id'] ?? cropId) &&
          (day == null ||
              t['shift_date'] == null ||
              day.compareTo(t['shift_date'] as String) <= 0),
    );
    if (closed || historical) {
      throw const FormatException(
        'This usage is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.',
      );
    }
  }

  // Demo ledger mirrors the transactional server's incremental FIFO allocations.
  Future<double> _resize(
    Map<String, dynamic> s,
    Map<String, dynamic> u,
    double target,
  ) async {
    _unarchiveProductsWithStock(s);
    final receipts = s['receipts'] as List;
    final allocations = u['allocations'] as List;
    final day = u['activity_date'] as String?;
    if (day != null && target > 0) {
      final product = _rows(
        s['products'],
      ).where((row) => row['id'] == u['product_id']).firstOrNull;
      if (product != null) {
        final history = [
          for (final receipt in receipts)
            if (receipt['product_id'] == u['product_id'])
              StoreStockAddition({
                ...product,
                ...Map<String, dynamic>.from(receipt as Map),
              }),
        ];
        final message = storePurchaseDateMessage(
          history,
          productId: u['product_id'] as String,
          productName: InventoryItem(product).name,
          consumptionDate: DateTime.parse(day),
        );
        if (message != null) throw FormatException(message);
      }
      // A treatment may move to an earlier day without changing its quantity.
      // Return only lots purchased after that day, then replace them from
      // eligible stock. Keep older allocated lots and their frozen costs.
      for (final a in allocations.toList()) {
        final r = receipts.firstWhere((r) => r['id'] == a['receipt']);
        final purchaseDay = _demoReceiptPurchaseDay(r);
        if (purchaseDay != null && purchaseDay.compareTo(day) <= 0) continue;
        await _assertDemoActivityAllowed(u);
        r['remaining'] = double.parse(
          ((r['remaining'] as num) + (a['quantity'] as num)).toStringAsFixed(3),
        );
        u['quantity'] = (u['quantity'] as num) - (a['quantity'] as num);
        allocations.remove(a);
      }
    }
    double delta = target - (u['quantity'] as num).toDouble();
    if (delta.abs() > .0000001) await _assertDemoActivityAllowed(u);
    if (delta > 0) {
      final lots = receipts
          .where(
            (r) =>
                r['product_id'] == u['product_id'] &&
                r['usage_blocked_at'] == null &&
                (day == null ||
                    (_demoReceiptPurchaseDay(r) != null &&
                        _demoReceiptPurchaseDay(r)!.compareTo(day) <= 0)),
          )
          .toList();
      final available = lots.fold<double>(
        0,
        (a, r) => a + (r['remaining'] as num).toDouble(),
      );
      if (delta > available + .0000001) {
        final totalAvailable = receipts
            .where(
              (r) =>
                  r['product_id'] == u['product_id'] &&
                  r['usage_blocked_at'] == null,
            )
            .fold<double>(
              0,
              (sum, r) => sum + (r['remaining'] as num).toDouble(),
            );
        if (delta > totalAvailable + .0000001) {
          throw const FormatException(
            'Not enough stock. Reduce the quantity or add stock first.',
          );
        }
        throw const FormatException(
          'Not enough Store stock purchased on or before the usage date. '
          'Choose a later date, add eligible stock, unblock a purchase, or reduce the quantity.',
        );
      }
      for (final r in lots) {
        final take = delta < (r['remaining'] as num)
            ? delta
            : (r['remaining'] as num).toDouble();
        if (take <= 0) continue;
        allocations.add({
          'receipt': r['id'],
          'quantity': take,
          'unit_cost':
              r['frozen_unit_cost'] ??
              (r['cost'] as num) / (r['quantity'] as num),
        });
        // The server stores receipt balances as numeric(14,3). Keep demo
        // arithmetic at that precision so a consumed lot reaches exact zero.
        r['remaining'] = double.parse(
          ((r['remaining'] as num) - take).toStringAsFixed(3),
        );
        r['ever_used'] = true;
        delta -= take;
        if (delta < .0000001) break;
      }
    } else if (delta < 0) {
      delta = -delta;
      for (final a in allocations.reversed.toList()) {
        final take = delta < (a['quantity'] as num)
            ? delta
            : (a['quantity'] as num).toDouble();
        final r = receipts.firstWhere((r) => r['id'] == a['receipt']);
        r['remaining'] = double.parse(
          ((r['remaining'] as num) + take).toStringAsFixed(3),
        );
        a['quantity'] = (a['quantity'] as num) - take;
        if ((a['quantity'] as num) < .0000001) allocations.remove(a);
        delta -= take;
        if (delta < .0000001) break;
      }
    }
    final cost = double.parse(
      allocations
          .fold<double>(
            0,
            (a, r) => a + (r['quantity'] as num) * (r['unit_cost'] as num),
          )
          .toStringAsFixed(2),
    );
    u['quantity'] = target;
    u['cost'] = cost;
    // Inline corrections/deletions persist their own atomic snapshot, so clear
    // archive metadata while returning FIFO stock as well as during _write.
    _unarchiveProductsWithStock(s);
    return cost;
  }

  Future<void> _saveFeed({
    required QuickPond pond,
    required DateTime date,
    required String? productId,
    required String? inventoryProductId,
    required List<double?> sessions,
    required double total,
    required String feedingTime,
    required String notes,
  }) async {
    await assertDemoFarmActive(pond.farmId);
    if (!demo) {
      if (inventoryProductId != null) {
        await _validateLivePurchaseDates(pond.farmId, [
          (productId: inventoryProductId, date: date, quantity: total),
        ]);
      }
      await db.rpc(
        'save_inventory_feed_record',
        params: {
          'p_pond_id': pond.id,
          'p_feed_date': seedDate(date),
          'p_feed_product_id': productId,
          'p_sessions': sessions.map((v) => v ?? 0).toList(),
          'p_total': total,
          'p_feeding_time': feedingTime,
          'p_notes': notes,
          'p_inventory_product': inventoryProductId,
        },
      );
      return;
    }
    final s = await _state();
    final usage = s['usage'] as List;
    final cropId = demoCropId(pond.data);
    final key = 'feed:${pond.id}:$cropId:${seedDate(date)}';
    final dayUsage = usage
        .where(
          (u) =>
              u['pond_id'] == pond.id &&
              u['source'] == 'Feed' &&
              u['activity_date'] == seedDate(date) &&
              (u['crop_id'] == null || u['crop_id'] == cropId),
        )
        .toList();
    if (dayUsage.length > 1) {
      throw const FormatException(
        'Use Daily records to edit this day with multiple pack options.',
      );
    }
    var u = dayUsage.firstOrNull;
    if (u != null && u['product_id'] != inventoryProductId) {
      await _resize(s, u as Map<String, dynamic>, 0);
      usage.remove(u);
      u = null;
    }
    double? cost;
    Map<String, dynamic>? item;
    if (inventoryProductId != null) {
      item = _rows(s['products']).firstWhere(
        (p) =>
            p['id'] == inventoryProductId &&
            p['farm_id'] == pond.farmId &&
            p['category'] == 'Feed',
      );
      u ??= {
        'key': '$key:${item['id']}',
        'product_id': item['id'],
        'pond_id': pond.id,
        'crop_id': cropId,
        'activity_date': seedDate(date),
        'source': 'Feed',
        'quantity': 0,
        'allocations': [],
      };
      if (!usage.contains(u)) usage.add(u);
      cost = await _resize(s, u as Map<String, dynamic>, total);
    }
    await QuickInputRepository(demo: true, inventoryWrite: true).saveFeedRecord(
      pondId: pond.id,
      date: date,
      productId: item?['feed_product_id'] ?? productId,
      sessions: sessions,
      total: total,
      feedingTime: feedingTime,
      fasting: false,
      notes: notes,
    );
    final prefs = await SharedPreferences.getInstance();
    final rows = (prefs.getStringList(QuickInputRepository.feedKey) ?? [])
        .map((r) => Map<String, dynamic>.from(jsonDecode(r)))
        .toList();
    double allocated = 0, cumulative = 0;
    final day = rows
        .where(
          (r) =>
              recordBelongsToCrop(r, pond.data, 'feed_date') &&
              r['feed_date'] == seedDate(date),
        )
        .toList();
    for (final r in day) {
      r['inventory_product_id'] = inventoryProductId;
      if (cost != null) {
        cumulative += (r['quantity_kg'] as num).toDouble();
        final next = double.parse(
          (cost * cumulative / total).toStringAsFixed(2),
        );
        r['cost_snapshot'] = next - allocated;
        allocated = next;
        r['feed_products'] = {
          'brand': item!['brand'],
          'product_name': 'Feed ${item['feed_code'] ?? item['feed_number']}',
        };
      } else {
        r.remove('cost_snapshot');
      }
    }
    await prefs.setStringList(
      QuickInputRepository.feedKey,
      rows.map(jsonEncode).toList(),
    );
    await _write(s);
  }

  Future<void> _treatment({
    required String request,
    required QuickPond pond,
    required DateTime date,
    required InventoryItem item,
    required double quantity,
  }) async {
    await assertDemoFarmActive(pond.farmId);
    if (!quantity.isFinite ||
        quantity <= 0 ||
        (quantity * 1000 - (quantity * 1000).round()).abs() > .00001) {
      throw const FormatException(
        'Enter a positive quantity with up to three decimals.',
      );
    }
    if (!demo) {
      await _validateLivePurchaseDates(pond.farmId, [
        (productId: item.id, date: date, quantity: quantity),
      ]);
      await db.rpc(
        'save_inventory_treatment',
        params: {
          'p_request': request,
          'p_pond': pond.id,
          'p_date': seedDate(date),
          'p_product': item.id,
          'p_quantity': quantity,
        },
      );
      return;
    }
    if (!pond.active ||
        date.isBefore(pond.stockingDate!) ||
        seedDate(date).compareTo(seedDate(DateTime.now())) > 0) {
      throw const FormatException('Choose a treatment date during this cycle.');
    }
    final s = await _state();
    final usage = s['usage'] as List;
    final key = 'treatment:$request';
    final old = usage.where((u) => u['key'] == key).firstOrNull;
    if (old != null) {
      if (old['pond_id'] != pond.id ||
          old['product_id'] != item.id ||
          old['quantity'] != quantity ||
          old['activity_date'] != seedDate(date)) {
        throw const FormatException('Treatment request already used.');
      }
      return;
    }
    if (item.data['farm_id'] != pond.farmId || item.category == 'Feed') {
      throw const FormatException('Choose treatment stock from this farm.');
    }
    final u = <String, dynamic>{
      'key': key,
      'product_id': item.id,
      'pond_id': pond.id,
      'crop_id': demoCropId(pond.data),
      'activity_date': seedDate(date),
      'source': 'Treatment',
      'quantity': 0,
      'allocations': [],
    };
    final cost = await _resize(s, u, quantity);
    usage.add(u);
    await DemoAppRepository().saveApplication(
      pondId: pond.id,
      catalogItemId: null,
      displayName: item.name,
      quantity: quantity,
      unit: item.unit,
      amount: cost,
      treatmentDate: date,
      productType: item.unit == 'kg'
          ? 'POWDER'
          : item.unit == 'L'
          ? 'LIQUID'
          : null,
    );
    final prefs = await SharedPreferences.getInstance();
    final applications =
        (prefs.getStringList('aqualedger.demo.applications.v1') ?? [])
            .map((r) => Map<String, dynamic>.from(jsonDecode(r)))
            .toList();
    applications.last['inventory_product_id'] = item.id;
    applications.last['id'] = request;
    await prefs.setStringList(
      'aqualedger.demo.applications.v1',
      applications.map(jsonEncode).toList(),
    );
    await _write(s);
  }

  Future<List<Map<String, dynamic>>> pondUsage(String farm) async {
    if (!demo) {
      return _rows(
        await db.rpc('get_inventory_pond_usage', params: {'p_farm': farm}),
      );
    }
    final ponds = await QuickInputRepository(demo: true).ponds();
    final ids = ponds.where((p) => p.farmId == farm).map((p) => p.id).toSet();
    final prefs = await SharedPreferences.getInstance();
    final cycles = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
        .map((r) => Map<String, dynamic>.from(jsonDecode(r)))
        .toList();
    for (final p in ponds.where(
      (p) => ids.contains(p.id) && p.stockingDate != null,
    )) {
      if (!cycles.any(
        (c) =>
            c['pond_id'] == p.id &&
            c['stocking_date'] == seedDate(p.stockingDate!),
      )) {
        cycles.add({
          'pond_id': p.id,
          'stocking_date': seedDate(p.stockingDate!),
          'closed_at': p.data['closed_at'],
          'batch_month': p.data['batch_month'],
        });
      }
    }
    return Future.wait(
      cycles.where((c) => ids.contains(c['pond_id'])).map((c) async {
        final id = '${c['pond_id']}:${c['stocking_date']}';
        final uses = await cropUsage(id);
        return {
          ...c,
          'id': id,
          'pond_name': ponds.firstWhere((p) => p.id == c['pond_id']).name,
          'total_cost': uses.fold<double>(
            0,
            (a, u) => a + (u['cost'] as num? ?? 0),
          ),
          'has_unpriced': uses.any(
            (row) => row['cost'] == null || row['has_unpriced'] == true,
          ),
        };
      }),
    );
  }

  Future<List<Map<String, dynamic>>> batchUsage(String farm) async {
    if (!demo) {
      try {
        final cycles = _rows(
          await db.rpc('get_store_batch_usage', params: {'p_farm': farm}),
        );
        final closed = {
          for (final cycle in cycles)
            if (cycle['closed_at'] != null) cycle['id'] as String: cycle,
        };
        final ids = closed.keys.toList();
        final dates = <String, String>{};
        // Read only operational harvest fields for cycles already authorized
        // by the farm-scoped RPC. A closure timestamp is not a harvest date.
        for (var start = 0; start < ids.length; start += 100) {
          final cropIds = ids.sublist(
            start,
            start + 100 > ids.length ? ids.length : start + 100,
          );
          var offset = 0;
          while (true) {
            final page = _rows(
              await db
                  .from('pond_harvest_records')
                  .select('id,crop_id,harvest_date,is_partial')
                  .inFilter('crop_id', cropIds)
                  .eq('is_partial', false)
                  .order('harvest_date', ascending: false)
                  .order('id')
                  .range(offset, offset + 99),
            );
            for (final harvest in page) {
              final id = harvest['crop_id'] as String?;
              final date = harvest['harvest_date'] as String?;
              final cycle = closed[id];
              if (cycle == null ||
                  harvest['is_partial'] != false ||
                  date == null ||
                  DateTime.tryParse(date) == null ||
                  date.compareTo(cycle['stocking_date'] as String) < 0) {
                continue;
              }
              if (dates[id] == null || date.compareTo(dates[id]!) > 0) {
                dates[id!] = date;
              }
            }
            if (page.length < 100) break;
            offset += page.length;
          }
        }
        return [
          for (final cycle in cycles)
            {...cycle, 'final_harvest_date': dates[cycle['id']]},
        ];
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202') {
          throw const FormatException(
            'Batch usage needs the latest Store database update. Please contact support.',
          );
        }
        rethrow;
      }
    }
    final cycles = await pondUsage(farm);
    final prefs = await SharedPreferences.getInstance();
    final harvests =
        (prefs.getStringList('aqualedger.demo.pond_harvest_records.v1') ?? [])
            .map((r) => Map<String, dynamic>.from(jsonDecode(r)))
            .toList();
    return Future.wait(
      cycles.map((cycle) async {
        final report = await cropReport(cycle['id']);
        final start = cycle['stocking_date'] as String;
        final finish = seedDate(report.endDate);
        final rows = harvests.where(
          (h) =>
              h['pond_id'] == cycle['pond_id'] &&
              (h['harvest_date'] as String).compareTo(start) >= 0 &&
              (h['harvest_date'] as String).compareTo(finish) <= 0,
        );
        final revenue = rows.fold<double>(
          0,
          (sum, h) => sum + (h['total_price'] as num? ?? 0),
        );
        final finalDates =
            rows
                .where((h) => h['is_partial'] == false)
                .map((h) => h['harvest_date'] as String)
                .toList()
              ..sort();
        return {
          ...cycle,
          'final_harvest_date': cycle['closed_at'] == null || finalDates.isEmpty
              ? null
              : finalDates.last,
          'total_cost': report.total,
          'feed_kg': report.rows
              .where((r) => report.category(r) == 'Feed')
              .fold<double>(
                0,
                (sum, r) => sum + (r['quantity'] as num).toDouble(),
              ),
          'revenue': double.parse(revenue.toStringAsFixed(2)),
          'has_unpriced': report.hasUnpriced,
          'has_unpriced_harvest': rows.any((h) => h['total_price'] == null),
          'has_overlapping_harvests': false,
        };
      }),
    );
  }

  Future<StoreCropReport> cropReport(String crop) async {
    if (!demo) {
      try {
        return StoreCropReport(
          Map<String, dynamic>.from(
            await db.rpc('get_store_crop_report', params: {'p_crop': crop})
                as Map,
          ),
        );
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST202') {
          throw const FormatException(
            'Pond Usage needs the latest Store database update. Please contact support.',
          );
        }
        rethrow;
      }
    }
    final parts = crop.split(':');
    final pondId = parts[0], start = parts[1];
    final prefs = await SharedPreferences.getInstance();
    final ponds = await QuickInputRepository(demo: true).ponds();
    final pond = ponds.where((p) => p.id == pondId).firstOrNull;
    if (pond == null) {
      throw const FormatException('This pond could not be found.');
    }
    final cycles = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
        .map((r) => Map<String, dynamic>.from(jsonDecode(r)))
        .toList();
    final cycle = cycles
        .where((c) => c['pond_id'] == pondId && c['stocking_date'] == start)
        .firstOrNull;
    final current =
        pond.stockingDate != null && seedDate(pond.stockingDate!) == start;
    final metadata = cycle ?? (current ? pond.data : <String, dynamic>{});
    final closed = DateTime.tryParse(metadata['closed_at'] ?? '');
    final expenses = <String, dynamic>{
      'PL':
          metadata['total_pl_price_rupees'] ??
          (current ? pond.data['total_pl_price_rupees'] : null) ??
          0,
      'Transportation':
          metadata['transportation_other_expenses_rupees'] ??
          (current
              ? pond.data['transportation_other_expenses_rupees']
              : null) ??
          0,
      'Other expenses': metadata['other_expenses_rupees'] ?? 0,
    };
    final transfers = <String, double>{};
    final finish = closed == null
        ? seedDate(DateTime.now())
        : seedDate(closed.toLocal());
    final feedRows =
        (prefs.getStringList(QuickInputRepository.feedKey) ?? const <String>[])
            .map((raw) => Map<String, dynamic>.from(jsonDecode(raw) as Map))
            .where(
              (row) =>
                  row['pond_id'] == pondId &&
                  (row['feed_date'] as String).compareTo(start) >= 0 &&
                  (row['feed_date'] as String).compareTo(finish) <= 0,
            );
    var unpricedInherited = demoOpeningFeedUnpriced(metadata, feedRows);
    for (final r in demoStoreTransfers(prefs)) {
      final shiftDate = r['shift_date'] as String;
      if (shiftDate.compareTo(start) < 0 || shiftDate.compareTo(finish) > 0) {
        continue;
      }
      bool matches(dynamic id) =>
          id == crop || id == metadata['id'] || id == pondId;
      final source =
          r['source_pond_id'] == pondId && matches(r['source_crop_id']);
      final destination =
          r['destination_pond_id'] == pondId &&
          matches(r['destination_crop_id']);
      if (!source && !destination) continue;
      if (r['store_costs_complete'] != true) unpricedInherited = true;
      for (final pair in {
        'Feed': 'feed_cost_rupees',
        'PL': 'pl_cost_rupees',
        'Transportation': 'transport_cost_rupees',
        'Treatments': 'application_cost_rupees',
        'Other expenses': 'other_cost_rupees',
      }.entries) {
        transfers[pair.key] =
            (transfers[pair.key] ?? 0) +
            (destination ? 1 : -1) * (r[pair.value] as num? ?? 0);
      }
    }
    return StoreCropReport({
      'crop_id': crop,
      'pond_name': pond.name,
      'stocking_date': start,
      'culture_origin_date': metadata['culture_origin_date'] ?? start,
      'end_date': closed == null
          ? seedDate(DateTime.now())
          : seedDate(closed.toLocal()),
      'closed': closed != null,
      'rows': await cropUsage(crop),
      'expenses': expenses,
      'transfers': transfers,
      'has_unpriced_inherited_costs': unpricedInherited,
    });
  }

  Future<List<Map<String, dynamic>>> cropUsage(String crop) async {
    if (!demo) {
      return _rows(
        await db.rpc('get_inventory_crop_usage', params: {'p_crop': crop}),
      );
    }
    final s = await _state();
    final parts = crop.split(':');
    final pondId = parts[0], start = parts[1];
    final prefs = await SharedPreferences.getInstance();
    final cycles = (prefs.getStringList(QuickInputRepository.cyclesKey) ?? [])
        .map((r) => Map<String, dynamic>.from(jsonDecode(r)));
    final cycle = cycles
        .where((c) => c['pond_id'] == pondId && c['stocking_date'] == start)
        .firstOrNull;
    final closed = DateTime.tryParse(cycle?['closed_at'] ?? '');
    final end = closed == null ? null : seedDate(closed.toLocal());
    bool within(String date) =>
        date.compareTo(start) >= 0 && (end == null || date.compareTo(end) <= 0);
    Map<String, dynamic>? product(dynamic id) =>
        _rows(s['products']).where((p) => p['id'] == id).firstOrNull;
    final result = <Map<String, dynamic>>[];
    final grouped = <String, Map<String, dynamic>>{};
    for (final raw
        in prefs.getStringList(QuickInputRepository.feedKey) ?? <String>[]) {
      final r = Map<String, dynamic>.from(jsonDecode(raw));
      if (r['pond_id'] != pondId || !within(r['feed_date'])) continue;
      final p = product(r['inventory_product_id']);
      final cost = r['inventory_product_id'] == null
          ? null
          : r['cost_snapshot'] as num?;
      final key =
          '${r['feed_date']}:${r['feed_product_id']}:${r['inventory_product_id']}';
      final row = grouped.putIfAbsent(
        key,
        () => {
          'activity_date': r['feed_date'],
          'name':
              p?['name'] ??
              '${r['feed_products']?['brand'] ?? 'Feed'} ${r['feed_products']?['product_name'] ?? ''}'
                  .trim(),
          'source': 'Feed',
          'category': 'Feed',
          'brand': p?['brand'] ?? r['feed_products']?['brand'],
          'feed_code': p?['feed_code'],
          'feed_number':
              p?['feed_number'] ??
              int.tryParse(
                RegExp(r'^Feed ([1-5])$')
                        .firstMatch(r['feed_products']?['product_name'] ?? '')
                        ?.group(1) ??
                    '',
              ),
          'has_unpriced': false,
          'quantity': 0.0,
          'unit': 'kg',
          'cost': cost == null ? null : 0.0,
          'package_weight': p?['package_weight'],
          'package_unit': p?['package_unit'],
          'from_inventory': r['inventory_product_id'] != null,
        },
      );
      if (cost == null) row['has_unpriced'] = true;
      row['quantity'] = (row['quantity'] as num) + (r['quantity_kg'] as num);
      if (cost != null) {
        row['cost'] = (row['cost'] as num? ?? 0) + cost;
      }
    }
    result.addAll(grouped.values);
    for (final raw
        in prefs.getStringList('aqualedger.demo.applications.v1') ??
            <String>[]) {
      final r = Map<String, dynamic>.from(jsonDecode(raw));
      final date =
          r['treatment_date'] as String? ??
          seedDate(DateTime.parse(r['application_date']).toLocal());
      if (r['pond_id'] != pondId || !within(date)) continue;
      final p = product(r['inventory_product_id']);
      final cost = r['inventory_product_id'] == null ? null : r['amount'];
      result.add({
        'activity_date': date,
        'name': r['display_name'],
        'source': 'Treatment',
        'category': p?['category'] ?? 'Other',
        'has_unpriced': cost == null,
        'quantity': r['quantity'],
        'unit': r['unit'],
        'cost': cost,
        'package_weight': p?['package_weight'],
        'package_unit': p?['package_unit'],
        'from_inventory': r['inventory_product_id'] != null,
      });
    }
    return result;
  }
}
