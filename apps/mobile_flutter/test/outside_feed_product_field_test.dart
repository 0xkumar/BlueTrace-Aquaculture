import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'package:aqualedger_mobile/core/data/local_feed_products_repository.dart';
import 'package:aqualedger_mobile/core/data/local_treatment_products_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_record_entry.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show feedProductsProvider, applicationCatalogProvider;
import 'package:aqualedger_mobile/features/farmer/outside_feed_product_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'record_form_test_support.dart';

void main() {
  setUp(seedRecordPond);
  final catalog = [
    const FeedProductInfo(id: 'admin-feed', label: 'Admin Brand · Grower'),
  ];
  Future<void> open(
    WidgetTester tester, {
    Future<List<FeedProductInfo>> Function()? load,
    bool treatment = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          feedProductsProvider.overrideWith(
            (ref) => load?.call() ?? Future.value(catalog),
          ),
          applicationCatalogProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          home: Scaffold(body: _FieldHarness(treatment: treatment)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('admin products and local choices precede Add Manually', (
    tester,
  ) async {
    await LocalFeedProductsRepository(
      accountId: 'demo',
      farmId: 'farm',
    ).add('My local feed');
    await open(tester);
    final field = tester.widget<AquaDropdownButton<String>>(
      find.byType(AquaDropdownButton<String>),
    );
    expect(field.items.map((item) => (item.child as Text).data), [
      'Admin Brand · Grower',
      'My local feed',
      'Add Manually',
    ]);
    await chooseRecordProduct(tester, 'Admin Brand · Grower');
    expect(
      tester
          .widget<OutsideFeedProductField>(find.byType(OutsideFeedProductField))
          .catalogId,
      'admin-feed',
    );
  });
  testWidgets(
    'manual additions persist after reopening and blank entry returns to the list',
    (tester) async {
      await open(tester);
      await enterRecordNameInField(tester, ' My   local feed ');
      expect(
        await LocalFeedProductsRepository(
          accountId: 'demo',
          farmId: 'farm',
        ).products(),
        ['My local feed'],
      );
      await chooseRecordProduct(tester, 'Add Manually');
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byTooltip('Choose from list'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<OutsideFeedProductField>(
              find.byType(OutsideFeedProductField),
            )
            .name,
        '',
      );
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await chooseRecordProduct(tester, 'My local feed');
      expect(
        tester
            .widget<OutsideFeedProductField>(
              find.byType(OutsideFeedProductField),
            )
            .catalogId,
        isNull,
      );
    },
  );
  testWidgets('manual duplicate of an admin product reuses its catalog ID', (
    tester,
  ) async {
    await open(tester);
    await enterRecordNameInField(tester, ' admin brand · grower ');
    expect(
      tester
          .widget<OutsideFeedProductField>(find.byType(OutsideFeedProductField))
          .catalogId,
      'admin-feed',
    );
    expect(
      await LocalFeedProductsRepository(
        accountId: 'demo',
        farmId: 'farm',
      ).products(),
      isEmpty,
    );
  });
  testWidgets(
    'manual treatment replaces the selector, validates and remembers only treatment choices',
    (tester) async {
      await open(tester, treatment: true);
      await chooseRecordProduct(tester, 'Add Manually');
      final input = find.byKey(const ValueKey('manual-treatment-name'));
      expect(find.byType(AquaDropdownButton<String>), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a product name, up to 120 characters.'),
        findsOneWidget,
      );
      await tester.enterText(input, ' My   Treatment ');
      await tester.pump();
      expect(
        tester
            .widget<OutsideFeedProductField>(
              find.byType(OutsideFeedProductField),
            )
            .name,
        ' My   Treatment ',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, 'My Treatment');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OutsideFeedProductField)),
      );
      expect(
        await container
            .read(farmTreatmentProductsRepositoryProvider('farm'))
            .products(),
        ['My Treatment'],
      );
      expect(
        await LocalFeedProductsRepository(
          accountId: 'demo',
          farmId: 'farm',
        ).products(),
        isEmpty,
      );
      await tester.tap(find.byTooltip('Choose from list'));
      await tester.pumpAndSettle();
      await chooseRecordProduct(tester, 'Add Manually');
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('catalog failure allows manual entry and can be retried', (
    tester,
  ) async {
    var fail = true;
    await open(
      tester,
      load: () async {
        if (fail) throw Exception('offline');
        return catalog;
      },
    );
    expect(find.text('Retry feed catalog'), findsOneWidget);
    await enterRecordNameInField(tester, 'Offline feed');
    fail = false;
    await tester.tap(find.text('Retry feed catalog'));
    await tester.pumpAndSettle();
    await chooseRecordProduct(tester, 'Admin Brand · Grower');
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'stored feed numbers the next action and deducts each saved quantity',
    (tester) async {
      final repo = InventoryRepository(demo: true);
      await repo.purchase(recordFeedPurchase(), 'stock');
      await pumpRecordForm(tester, repo: repo);
      expect(find.text('Feed 1'), findsOneWidget);
      expect(find.text('Quantity *'), findsOneWidget);
      await chooseRecordProduct(tester, 'Avanti · Feed 2');
      await tester.enterText(recordQuantity(), '4');
      await saveRecordForm(tester);
      expect(find.text('+ Add Feed 2'), findsOneWidget);
      expect((await repo.stock('farm')).single.remaining, 96);
      final first = (await repo.recordEntries(
        testRecordPond(),
        feed: true,
        date: DateTime.now(),
      )).single;
      expect(first.inventoryProductId, (await repo.stock('farm')).single.id);
      expect(first.fromStore, isTrue);
      await tester.ensureVisible(find.text('+ Add Feed 2'));
      await tester.tap(find.text('+ Add Feed 2'));
      await tester.pumpAndSettle();
      expect(find.text('Feed 2'), findsOneWidget);
      expect(find.text('Quantity *'), findsNWidgets(2));
      await tester.enterText(recordQuantity().last, '5');
      await saveRecordForm(tester);
      expect(find.text('+ Add Feed 3'), findsOneWidget);
      expect(
        (await repo.recordEntries(
          testRecordPond(),
          feed: true,
          date: DateTime.now(),
        )).map((PondRecordEntry row) => row.quantity),
        [4, 5],
      );
      expect((await repo.stock('farm')).single.remaining, 91);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> enterRecordNameInField(WidgetTester tester, String name) async {
  await chooseRecordProduct(tester, 'Add Manually');
  await tester.enterText(find.byKey(const ValueKey('manual-feed-name')), name);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsNothing);
  await tester.tap(find.byTooltip('Choose from list'));
  await tester.pumpAndSettle();
}

class _FieldHarness extends StatefulWidget {
  const _FieldHarness({this.treatment = false});
  final bool treatment;
  @override
  State<_FieldHarness> createState() => _FieldHarnessState();
}

class _FieldHarnessState extends State<_FieldHarness> {
  String name = '';
  String? catalogId;
  @override
  Widget build(BuildContext context) => OutsideFeedProductField(
    farmId: 'farm',
    name: name,
    catalogId: catalogId,
    enabled: true,
    treatment: widget.treatment,
    decoration: const InputDecoration(),
    onSelected: (value, id) => setState(() {
      name = value;
      catalogId = id;
    }),
  );
}
