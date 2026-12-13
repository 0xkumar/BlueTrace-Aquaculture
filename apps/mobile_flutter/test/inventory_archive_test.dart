import 'dart:convert';

import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _phone = '+919999999999';
const _archivedAt = '2026-10-01T05:00:00Z';

Map<String, dynamic> _product({double remaining = 0, bool archived = false}) =>
    {
      'id': 'product',
      'farm_id': 'farm',
      'name': 'Pond Care',
      'category': 'Chemicals',
      'unit': 'kg',
      'stock_total': 10,
      'total': 10,
      'remaining': remaining,
      if (archived) ...{
        'archived_at': _archivedAt,
        'archived_by': 'original-owner',
      },
    };

void _seed({
  String role = 'OWNER',
  double remaining = 0,
  bool archived = false,
}) {
  SharedPreferences.setMockInitialValues({
    'aqualedger.demo.account-phone.v1': _phone,
    'aqualedger.demo.role.919999999999.v1': role,
    InventoryRepository.demoKey: jsonEncode({
      'products': [_product(remaining: remaining, archived: archived)],
      'receipts': [
        {
          'id': 'receipt',
          'product_id': 'product',
          'quantity': 10,
          'remaining': remaining,
          'cost': 100,
          'received_at': '2026-10-01T05:00:00Z',
          'previous_quantity': 0,
          'quantity_after': 10,
        },
      ],
      'usage': [
        {
          'key': 'treatment:original',
          'product_id': 'product',
          'quantity': 10 - remaining,
          'cost': (10 - remaining) * 10,
          'allocations': [
            {'receipt': 'receipt', 'quantity': 10 - remaining, 'unit_cost': 10},
          ],
        },
      ],
    }),
  });
}

Future<Map<String, dynamic>> _state() async =>
    jsonDecode(
          (await SharedPreferences.getInstance()).getString(
            InventoryRepository.demoKey,
          )!,
        )
        as Map<String, dynamic>;

InventoryPurchase _restock() => InventoryPurchase(
  farmId: 'farm',
  category: 'Chemicals',
  name: 'pond care',
  quantity: 5,
  unit: 'kg',
  price: 50,
);

class _ReadOnlyManagerRepository extends InventoryRepository {
  _ReadOnlyManagerRepository() : super(demo: true);
  @override
  Future<StoreAccess> storeAccess(String farm) async =>
      const StoreAccess(canAdd: false, canRemove: false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(_seed);

  test(
    'legacy metadata defaults to active and positive cached stock stays visible',
    () {
      expect(InventoryItem(_product()).isArchived, isFalse);
      expect(InventoryItem(_product()).archivedAt, isNull);
      final archived = InventoryItem(_product(archived: true));
      expect(archived.isArchived, isTrue);
      expect(archived.archivedAt, DateTime.parse(_archivedAt));
      expect(archived.archivedBy, 'original-owner');
      expect(
        InventoryItem(_product(archived: true, remaining: 1)).isArchived,
        isFalse,
      );
      expect(
        InventoryItem(_product(archived: true, remaining: 1e-10)).isArchived,
        isFalse,
      );
    },
  );

  for (final role in ['OWNER', 'MANAGER']) {
    test(
      '$role archives zero stock and restores without deleting identity or history',
      () async {
        _seed(role: role);
        final repository = InventoryRepository(demo: true);
        final before = await _state();
        final historyBefore = (await repository.stockHistory('farm')).single;
        await repository.setProductArchived(
          farmId: 'farm',
          productId: 'product',
          archived: true,
        );
        final archivedState = await _state();
        final archived = (await repository.stock('farm')).single;
        expect(archived.id, 'product');
        expect(archived.isArchived, isTrue);
        expect(archived.archivedBy, _phone);
        expect(archived.purchasedTotal, 10);
        expect(archived.remaining, 0);
        expect(archivedState['receipts'], before['receipts']);
        expect(archivedState['usage'], before['usage']);
        // A fresh repository still returns the archived ID for protocol edits.
        expect(
          (await InventoryRepository(
            demo: true,
          ).stock('farm')).single.isArchived,
          isTrue,
        );
        final historyAfter = (await repository.stockHistory('farm')).single;
        expect(historyAfter.id, historyBefore.id);
        expect(historyAfter.name, historyBefore.name);
        expect(historyAfter.quantity, historyBefore.quantity);
        expect(historyAfter.totalPrice, historyBefore.totalPrice);
        expect(historyAfter.quantityAfter, historyBefore.quantityAfter);
        await repository.setProductArchived(
          farmId: 'farm',
          productId: 'product',
          archived: false,
        );
        final restored = (await repository.stock('farm')).single;
        expect(restored.id, 'product');
        expect(restored.isArchived, isFalse);
        expect(restored.archivedAt, isNull);
        expect(restored.archivedBy, isNull);
        expect((await _state())['receipts'], before['receipts']);
        expect((await _state())['usage'], before['usage']);
      },
    );
  }

  test(
    'archive retries preserve the first timestamp and actor; restore is idempotent',
    () async {
      final repository = InventoryRepository(demo: true);
      await repository.setProductArchived(
        farmId: 'farm',
        productId: 'product',
        archived: true,
      );
      final first = await _state();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'aqualedger.demo.account-phone.v1',
        '+918888888888',
      );
      await prefs.setString('aqualedger.demo.role.918888888888.v1', 'MANAGER');
      await repository.setProductArchived(
        farmId: 'farm',
        productId: 'product',
        archived: true,
      );
      expect(await _state(), first);
      await repository.setProductArchived(
        farmId: 'farm',
        productId: 'product',
        archived: false,
      );
      final restored = await _state();
      await repository.setProductArchived(
        farmId: 'farm',
        productId: 'product',
        archived: false,
      );
      expect(await _state(), restored);
    },
  );

  for (final archived in [false, true]) {
    test(
      'worker cannot ${archived ? 'archive' : 'restore'} a product',
      () async {
        _seed(role: 'WORKER', archived: !archived);
        final before = await _state();
        await expectLater(
          InventoryRepository(demo: true).setProductArchived(
            farmId: 'farm',
            productId: 'product',
            archived: archived,
          ),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('Store write access'),
            ),
          ),
        );
        expect(await _state(), before);
      },
    );
  }

  test('read-only Store access denies both archive and restore', () async {
    _seed(role: 'MANAGER');
    final before = await _state();
    for (final archived in [true, false]) {
      await expectLater(
        _ReadOnlyManagerRepository().setProductArchived(
          farmId: 'farm',
          productId: 'product',
          archived: archived,
        ),
        throwsFormatException,
      );
    }
    expect(await _state(), before);
  });

  test(
    'positive stock, wrong-farm IDs, missing IDs and empty IDs cannot be archived',
    () async {
      _seed(remaining: 1);
      final before = await _state();
      final repository = InventoryRepository(demo: true);
      await expectLater(
        repository.setProductArchived(
          farmId: 'farm',
          productId: 'product',
          archived: true,
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Only out-of-stock'),
          ),
        ),
      );
      for (final (farm, product) in [
        ('another-farm', 'product'),
        ('farm', 'missing'),
        ('', 'product'),
        ('farm', ''),
      ]) {
        await expectLater(
          repository.setProductArchived(
            farmId: farm,
            productId: product,
            archived: true,
          ),
          throwsFormatException,
        );
      }
      expect(await _state(), before);
    },
  );

  test(
    'restocking an archived product clears saved metadata while retaining its ID and old receipt',
    () async {
      _seed(archived: true);
      final repository = InventoryRepository(demo: true);
      final original = (await _state())['receipts'];
      await repository.purchase(_restock(), 'restock');
      final product = (await InventoryRepository(
        demo: true,
      ).stock('farm')).single;
      expect(product.id, 'product');
      expect(product.remaining, 5);
      expect(product.purchasedTotal, 15);
      expect(product.isArchived, isFalse);
      expect(product.archivedAt, isNull);
      expect(product.archivedBy, isNull);
      expect((await _state())['receipts'].first, original.first);
      expect(
        (await repository.stockHistory('farm')).map((row) => row.id).toSet(),
        {'receipt', 'restock'},
      );
    },
  );

  test(
    'any positive demo balance prevents archiving without being rounded away',
    () async {
      _seed(remaining: 1e-10);
      final before = await _state();
      final repository = InventoryRepository(demo: true);
      await expectLater(
        repository.setProductArchived(
          farmId: 'farm',
          productId: 'product',
          archived: true,
        ),
        throwsFormatException,
      );
      expect((await repository.stock('farm')).single.remaining, 1e-10);
      expect(await _state(), before);
    },
  );

  test(
    'fractional feed correction and reconsumption leave exact zero like database receipts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final day = DateTime.now().toUtc().add(
        const Duration(hours: 5, minutes: 30),
      );
      final today = DateTime(day.year, day.month, day.day);
      final pond = QuickPond({
        'id': 'pond',
        'farm_id': 'farm',
        'name': 'Pond One',
        'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
        'status': 'ACTIVE',
        'check_tray_count': 3,
        'purchased_pl': 10000,
        'bonus_pl': 0,
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(QuickInputRepository.pondsKey, [
        jsonEncode(pond.data),
      ]);
      final repository = InventoryRepository(demo: true);
      await repository.purchase(
        InventoryPurchase(
          farmId: 'farm',
          category: 'Feed',
          name: 'Avanti',
          brand: 'Avanti',
          feedCode: '3SP',
          quantity: .3,
          unit: 'kg',
          packageWeight: 25,
          packageUnit: 'bags',
          price: 1000,
        ),
        'fractional',
      );
      final item = (await repository.stock('farm')).single;
      PondRecordEntry entry(int session, double quantity, {String? revision}) =>
          PondRecordEntry(
            id: 'record-$session',
            date: today,
            name: item.name,
            quantity: quantity,
            inventoryProductId: item.id,
            feedProductId: item.feedProductId,
            session: session,
            unit: item.unit,
            expectedRevision: revision,
          );
      final initial = await repository.saveRecordEntries(pond, [
        entry(1, .1),
        entry(2, .2),
      ], feed: true);
      expect((await repository.stock('farm')).single.remaining, 0);
      await repository.setProductArchived(
        farmId: 'farm',
        productId: item.id,
        archived: true,
      );
      final corrected = (await repository.saveRecordEntries(pond, [
        entry(2, .1, revision: initial.last.revision),
      ], feed: true)).single;
      expect((await repository.stock('farm')).single.archivedAt, isNull);
      await repository.saveRecordEntries(pond, [
        entry(1, .15, revision: initial.first.revision),
        entry(2, .15, revision: corrected.revision),
      ], feed: true);
      expect((await repository.stock('farm')).single.remaining, 0);
      expect((await _state())['receipts'].single['remaining'], 0);
      await repository.setProductArchived(
        farmId: 'farm',
        productId: item.id,
        archived: true,
      );
      expect((await repository.stock('farm')).single.isArchived, isTrue);
    },
  );

  test(
    'archive and a simultaneous restock serialize without losing receipts or hiding positive stock',
    () async {
      final repository = InventoryRepository(demo: true);
      await Future.wait([
        repository.setProductArchived(
          farmId: 'farm',
          productId: 'product',
          archived: true,
        ),
        repository.purchase(_restock(), 'restock'),
      ]);
      final product = (await repository.stock('farm')).single;
      expect(product.id, 'product');
      expect(product.remaining, 5);
      expect(product.archivedAt, isNull);
      expect(product.isArchived, isFalse);
      expect(await repository.stockHistory('farm'), hasLength(2));
    },
  );

  for (final feed in [false, true]) {
    for (final deletion in [false, true]) {
      test(
        '${feed ? 'feed' : 'treatment'} ${deletion ? 'deletion' : 'correction'} returns stock and persists restored visibility',
        () async {
          SharedPreferences.setMockInitialValues({});
          final day = DateTime.now().toUtc().add(
            const Duration(hours: 5, minutes: 30),
          );
          final today = DateTime(day.year, day.month, day.day);
          final pond = QuickPond({
            'id': 'pond',
            'farm_id': 'farm',
            'name': 'Pond One',
            'stocking_date': seedDate(today.subtract(const Duration(days: 10))),
            'status': 'ACTIVE',
            'check_tray_count': 3,
            'purchased_pl': 10000,
            'bonus_pl': 0,
          });
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringList(QuickInputRepository.pondsKey, [
            jsonEncode(pond.data),
          ]);
          final repository = InventoryRepository(demo: true);
          await repository.purchase(
            feed
                ? InventoryPurchase(
                    farmId: 'farm',
                    category: 'Feed',
                    name: 'Avanti',
                    brand: 'Avanti',
                    feedCode: '3SP',
                    quantity: 1,
                    unit: 'bags',
                    packageWeight: 25,
                    packageUnit: 'bags',
                    price: 1000,
                  )
                : _restock(),
            'purchase',
          );
          final item = (await repository.stock('farm')).single;
          final saved = (await repository.saveRecordEntries(pond, [
            PondRecordEntry(
              id: 'record',
              date: today,
              name: item.name,
              quantity: item.remaining,
              inventoryProductId: item.id,
              feedProductId: item.feedProductId,
              session: feed ? 1 : null,
              unit: item.unit,
            ),
          ], feed: feed)).single;
          expect((await repository.stock('farm')).single.remaining, 0);
          await repository.setProductArchived(
            farmId: 'farm',
            productId: item.id,
            archived: true,
          );
          expect((await repository.stock('farm')).single.isArchived, isTrue);
          if (deletion) {
            await repository.deleteRecordEntry(pond, saved, feed: feed);
          } else {
            await repository.saveRecordEntries(pond, [
              PondRecordEntry(
                id: saved.id,
                date: saved.date,
                name: saved.name,
                quantity: 1,
                inventoryProductId: saved.inventoryProductId,
                feedProductId: saved.feedProductId,
                session: saved.session,
                unit: saved.unit,
                expectedRevision: saved.revision,
              ),
            ], feed: feed);
          }
          final restored = (await InventoryRepository(
            demo: true,
          ).stock('farm')).single;
          expect(restored.id, item.id);
          expect(
            restored.remaining,
            deletion ? item.remaining : item.remaining - 1,
          );
          expect(restored.purchasedTotal, item.purchasedTotal);
          expect(restored.isArchived, isFalse);
          expect(restored.archivedAt, isNull);
          expect(restored.archivedBy, isNull);
          expect((await repository.stockHistory('farm')).single.id, 'purchase');
          expect((await _state())['products'].single['archived_at'], isNull);
        },
      );
    }
  }

  test('live archive and restore send exact scoped RPC parameters', () async {
    final requests = <Map<String, dynamic>>[];
    final client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/rpc/set_inventory_product_archived');
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response('', 204, request: request);
      }),
    );
    addTearDown(client.dispose);
    final repository = InventoryRepository(demo: false, client: client);
    for (final archived in [true, false]) {
      await repository.setProductArchived(
        farmId: 'farm',
        productId: 'product',
        archived: archived,
      );
    }
    expect(requests, [
      {'p_farm': 'farm', 'p_product': 'product', 'p_archived': true},
      {'p_farm': 'farm', 'p_product': 'product', 'p_archived': false},
    ]);
  });

  test(
    'live stock retains archived IDs and supports older responses without archive fields',
    () async {
      final client = SupabaseClient(
        'https://example.invalid',
        'test-key',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/rest/v1/rpc/get_inventory_stock');
          expect(jsonDecode(request.body), {'p_farm': 'farm'});
          return http.Response(
            jsonEncode([
              _product(archived: true),
              {..._product(), 'id': 'legacy'},
              {..._product(archived: true, remaining: 1), 'id': 'returned'},
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final items = await InventoryRepository(
        demo: false,
        client: client,
      ).stock('farm');
      expect(items.map((item) => item.id), ['product', 'legacy', 'returned']);
      expect(items.map((item) => item.isArchived), [true, false, false]);
    },
  );

  for (final code in ['PGRST202', '42501', '22023']) {
    test(
      'live $code ${code == 'PGRST202' ? 'explains the needed database update' : 'retains the server permission or stock error'}',
      () async {
        final client = SupabaseClient(
          'https://example.invalid',
          'test-key',
          httpClient: MockClient(
            (request) async => http.Response(
              jsonEncode({
                'code': code,
                'message': 'Cannot archive this product.',
              }),
              code == 'PGRST202' ? 404 : 400,
              headers: {'content-type': 'application/json'},
              request: request,
            ),
          ),
        );
        addTearDown(client.dispose);
        await expectLater(
          InventoryRepository(demo: false, client: client).setProductArchived(
            farmId: 'farm',
            productId: 'product',
            archived: true,
          ),
          code == 'PGRST202'
              ? throwsA(
                  isA<FormatException>().having(
                    (error) => error.message,
                    'message',
                    contains('latest database update'),
                  ),
                )
              : throwsA(
                  isA<PostgrestException>().having(
                    (error) => error.code,
                    'code',
                    code,
                  ),
                ),
        );
      },
    );
  }
}
