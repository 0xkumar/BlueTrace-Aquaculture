import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:convert';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/features/farmer/quick_feed_form.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_record_forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

QuickPond testRecordPond() => QuickPond({
  'id': 'pond',
  'name': 'Pond One',
  'farm_id': 'farm',
  'species': 'VANNAMEI',
  'stocking_date': seedDate(DateTime.now().subtract(const Duration(days: 30))),
  'purchased_pl': 10000,
  'bonus_pl': 0,
  'check_tray_count': 4,
  'status': 'ACTIVE',
});
void seedRecordPond() => SharedPreferences.setMockInitialValues({
  'bluetrace.active-farm.v1:demo': 'farm',
  'aqualedger.demo.farms.v1': [
    jsonEncode({'id': 'farm', 'name': 'Pond farm'}),
  ],
  QuickInputRepository.pondsKey: [jsonEncode(testRecordPond().data)],
});
Future<void> pumpRecordForm(
  WidgetTester tester, {
  bool feed = true,
  QuickPond? pond,
  InventoryRepository? repo,
  DateTime Function()? now,
  double textScale = 1,
  List<FarmChoice>? storeFarms,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        inventoryRepositoryProvider.overrideWithValue(
          repo ?? InventoryRepository(demo: true),
        ),
        if (storeFarms != null)
          seedFarmsProvider.overrideWith((ref) async => storeFarms),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        theme: AquaTheme.light,
        home: Scaffold(
          body: feed
              ? QuickFeedForm(pond: pond ?? testRecordPond(), now: now)
              : QuickRecordForm(
                  pond: pond ?? testRecordPond(),
                  kind: QuickInputKind.treatment,
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder recordQuantity() => find.byWidgetPredicate(
  (widget) =>
      widget is TextField &&
      (widget.key as ValueKey?)?.value.toString().startsWith('quantity-') ==
          true,
);
Finder recordName() => find.byWidgetPredicate(
  (widget) =>
      widget is TextField &&
      (widget.key as ValueKey?)?.value.toString().startsWith('name-') == true,
);
Finder recordOptions({bool feed = true}) => find.byWidgetPredicate(
  (widget) =>
      widget is PopupMenuButton<String> &&
      (widget.key as ValueKey?)?.value.toString().startsWith(
            '${feed ? 'feed' : 'treatment'}-menu-',
          ) ==
          true,
);

Future<void> openRecordOptions(WidgetTester tester, {bool feed = true}) async {
  final menu = recordOptions(feed: feed).last;
  await tester.ensureVisible(menu);
  await tester.pumpAndSettle();
  await tester.tap(menu);
  await tester.pumpAndSettle();
}

Future<void> editRecordForm(WidgetTester tester, {bool feed = true}) async {
  await openRecordOptions(tester, feed: feed);
  await tester.tap(find.text('Edit ${feed ? 'feed' : 'treatment'}'));
  await tester.pumpAndSettle();
}

Future<void> addRecord(WidgetTester tester, {bool feed = true}) async {
  final button = find.byKey(ValueKey('add-${feed ? 'feed' : 'treatment'}'));
  if (button.evaluate().isNotEmpty) {
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }
}

Future<void> chooseRecordProduct(WidgetTester tester, String name) async {
  final field = find.byType(AquaDropdownFormField<String>).last;
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(
    find
        .byWidgetPredicate(
          (widget) =>
              widget is Text &&
              (widget.data == name ||
                  widget.data?.startsWith('$name · ') == true),
        )
        .last,
  );
  await tester.pumpAndSettle();
}

Future<void> saveRecordForm(WidgetTester tester, {bool feed = true}) async {
  await tester.pump();
  final button = find.byKey(ValueKey('save-${feed ? 'feed' : 'treatment'}'));
  if (button.evaluate().isEmpty) {
    await editRecordForm(tester, feed: feed);
    return;
  }
  await tester.tap(button);
  await tester.pumpAndSettle();
}

InventoryPurchase recordFeedPurchase({
  int number = 2,
  double bags = 4,
  DateTime? recordDate,
}) => InventoryPurchase(
  farmId: 'farm',
  category: 'Feed',
  name: 'Avanti',
  brand: 'Avanti',
  feedNumber: number,
  recordDate: recordDate,
  quantity: bags,
  unit: 'bags',
  packageWeight: 25,
  packageUnit: 'bags',
  price: 1000,
);

InventoryPurchase recordTreatmentPurchase({
  String category = 'Probiotics',
  String name = 'Pond care',
  double quantity = 100,
  DateTime? recordDate,
}) => InventoryPurchase(
  farmId: 'farm',
  category: category,
  name: name,
  recordDate: recordDate,
  quantity: quantity,
  unit: 'kg',
  packageWeight: ['Probiotics', 'Minerals'].contains(category) ? 1 : null,
  packageUnit: ['Probiotics', 'Minerals'].contains(category) ? 'packets' : null,
  price: 1000,
);

Future<void> seedTrayDayFeeds({
  String pondId = 'pond',
  DateTime? date,
  List<int> numbers = const [1, 2, 3],
}) async {
  final india = DateTime.now().toUtc().add(
    const Duration(hours: 5, minutes: 30),
  );
  final day = seedDate(date ?? DateTime(india.year, india.month, india.day));
  final prefs = await SharedPreferences.getInstance();
  final rows = (prefs.getStringList(QuickInputRepository.feedKey) ?? [])
      .map((s) => Map<String, dynamic>.from(jsonDecode(s)))
      .toList();
  rows.removeWhere((r) => r['pond_id'] == pondId && r['feed_date'] == day);
  rows.addAll([
    for (final number in numbers)
      {
        'id': 'test-feed-$pondId-$day-$number',
        'pond_id': pondId,
        'feed_date': day,
        'session_number': number,
        'session_label': 'Feed $number',
        'quantity_kg': number == 1
            ? 12.5
            : number == 2
            ? 8.0
            : 6.0,
        'feed_products': {'brand': 'Test', 'product_name': 'Feed'},
        'created_at': DateTime.now().toUtc().toIso8601String(),
      },
  ]);
  await prefs.setStringList(
    QuickInputRepository.feedKey,
    rows.map(jsonEncode).toList(),
  );
}

Future<void> selectTrayFeed(
  WidgetTester tester,
  int number, {
  bool open = true,
  bool first = false,
}) async {
  final detail = find.text('Feed $number Check Tray Observation');
  if (detail.evaluate().isNotEmpty) {
    await tester.ensureVisible(detail);
    await tester.pumpAndSettle();
    return;
  }
  final list = find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .last;
  await tester.drag(list, const Offset(0, 4000));
  await tester.pumpAndSettle();
  final heading = find.text('Feed $number Check Tray');
  await tester.scrollUntilVisible(heading, 200, scrollable: list);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(detail, 100, scrollable: list);
  await tester.pumpAndSettle();
}

Finder trayTimeField(int feed) => find.descendant(
  of: find.byKey(ValueKey('tray-observation-feed-$feed')),
  matching: find.byType(AquaDropdownFormField<int>),
);
