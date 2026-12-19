import 'package:aqualedger_mobile/core/widgets/aqua_dropdown.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/inventory_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/data/store_pl_repository.dart';
import 'package:aqualedger_mobile/core/domain/store_pl_purchase.dart';
import 'package:aqualedger_mobile/core/domain/store_stock_history.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:aqualedger_mobile/features/farmer/inventory_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';
import 'store_record_tabs_test.dart' show chooseStoreCategory;

class FormPlRepository extends StorePlRepository {
  FormPlRepository() : super(demo: true);

  final records = <StorePlRecord>[];
  final removals = <StorePlRemoval>[];
  final requests = <String>[];
  StorePlBalance available = const StorePlBalance(
    purchasedPl: 100000,
    bonusPl: 10000,
  );
  int balanceCalls = 0;
  int failures = 0;
  int balanceFailures = 0;
  Completer<StorePlBalance>? pendingBalance;
  Completer<void>? pendingSave;

  @override
  Future<StorePlBalance> balance(String farm) async {
    balanceCalls++;
    if (balanceFailures > 0) {
      balanceFailures--;
      throw StateError('Offline');
    }
    if (pendingBalance != null) return pendingBalance!.future;
    return available;
  }

  @override
  Future<String> save(StorePlRecord record, String request) async {
    records.add(record);
    requests.add(request);
    if (pendingSave != null) await pendingSave!.future;
    if (failures > 0) {
      failures--;
      throw StateError('Offline');
    }
    return 'saved-pl-record';
  }

  @override
  Future<String> remove(StorePlRemoval removal, String request) async {
    removals.add(removal);
    requests.add(request);
    if (pendingSave != null) await pendingSave!.future;
    if (failures > 0) {
      failures--;
      throw StateError('Offline');
    }
    return 'saved-pl-removal';
  }
}

Finder plField(String id) => find.byKey(ValueKey('store-pl-$id'));
Finder get plUnit => find.byWidgetPredicate(
  (widget) =>
      widget is AquaDropdownFormField<bool> &&
      (widget.key as ValueKey?)?.value.toString().startsWith(
            'store-pl-price-unit-',
          ) ==
          true,
);

Future<void> revealPl(
  WidgetTester tester,
  Finder finder, {
  double delta = 180,
}) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      delta,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .last,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

Future<void> enterPl(WidgetTester tester, String id, String text) async {
  final finder = plField(id);
  await revealPl(tester, finder, delta: id == 'purchased' ? -180 : 180);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

String plText(WidgetTester tester, String id) =>
    tester.widget<TextFormField>(plField(id)).controller!.text;

bool plReadOnly(WidgetTester tester, String id) => tester
    .widget<TextField>(
      find.descendant(of: plField(id), matching: find.byType(TextField)),
    )
    .readOnly;

Future<void> choosePlUnit(WidgetTester tester, String unit) async {
  if (plUnit.evaluate().isEmpty) {
    await revealPl(tester, plField('purchased'), delta: -180);
  }
  await revealPl(tester, plUnit);
  await tester.tap(plUnit);
  await tester.pumpAndSettle();
  await tester.tap(find.text(unit).last);
  await tester.pumpAndSettle();
}

Future<void> pumpPlForm(
  WidgetTester tester,
  FormPlRepository repository, {
  double width = 390,
  double scale = 1,
  Future<StoreAccess> Function()? access,
  GlobalKey? boundary,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        inventoryRepositoryProvider.overrideWithValue(
          InventoryRepository(demo: true),
        ),
        storePlRepositoryProvider.overrideWithValue(repository),
        storeAccessProvider('farm').overrideWith(
          (ref) =>
              access?.call() ??
              Future.value(const StoreAccess(canAdd: true, canRemove: true)),
        ),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AquaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const InventoryManageItemScreen(
                      farm: FarmChoice('farm', 'Blue Farm'),
                      initialCategory: 'PL Purchase',
                    ),
                  ),
                ),
                child: const Text('Open PL Purchase'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open PL Purchase'));
  await tester.pumpAndSettle();
  await chooseStoreCategory(tester, 'PL Purchase');
}

Future<void> fillPlForm(WidgetTester tester) async {
  await enterPl(tester, 'purchased', '100000');
  await enterPl(tester, 'bonus', '10000');
  await enterPl(tester, 'each-price', '35');
  await enterPl(tester, 'transport', '1500');
}

void main() {
  setUp(seedRecordPond);

  testWidgets(
    'changing the PL price unit does not restore the completed price input',
    (tester) async {
      await pumpPlForm(tester, FormPlRepository());
      await enterPl(tester, 'each-price', '35');
      final priceInput = tester.widget<EditableText>(
        find.descendant(
          of: plField('each-price'),
          matching: find.byType(EditableText),
        ),
      );
      expect(priceInput.focusNode.hasFocus, isTrue);
      await choosePlUnit(tester, 'Rupees');
      expect(plText(tester, 'each-price'), '0.35');
      expect(priceInput.focusNode.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('PL and pond records use the same compact input boxes', (
    tester,
  ) async {
    await pumpRecordForm(tester);
    final dateHeight = tester
        .getSize(find.byKey(const ValueKey('feed-date')))
        .height;
    final quantityHeight = tester.getSize(recordQuantity()).height;
    final saveHeight = tester
        .getSize(find.byKey(const ValueKey('save-feed')))
        .height;
    await tester.pumpWidget(const SizedBox());
    await pumpPlForm(tester, FormPlRepository());
    expect(
      tester.widget<Text>(find.text('Purchased PL')).textSpan!.style,
      CompactRecordControls.label,
    );
    final field = tester.widget<TextField>(
      find.descendant(
        of: plField('purchased'),
        matching: find.byType(TextField),
      ),
    );
    expect(field.style, CompactRecordControls.value);
    expect(tester.getSize(plField('date')).height, dateHeight);
    expect(
      tester
          .getSize(
            find.descendant(
              of: plField('purchased'),
              matching: find.byType(TextField),
            ),
          )
          .height,
      quantityHeight,
    );
    expect(tester.getSize(plField('save')).height, saveHeight);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: plField('total'),
              matching: find.byType(TextField),
            ),
          )
          .readOnly,
      isTrue,
    );
    expect(
      tester.getTopLeft(plField('date')).dy,
      lessThan(tester.getTopLeft(plField('purchased')).dy),
    );
    expect(plField('mode-false'), findsNothing);
    expect(plField('mode-true'), findsNothing);
    expect(find.text('Manage Item'), findsNothing);
    await revealPl(tester, plUnit);
    expect(
      tester.getTopLeft(plUnit).dy,
      tester.getTopLeft(plField('each-price')).dy,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'PL totals charge purchased only, preserve unit value and remain automatic',
    (tester) async {
      await pumpPlForm(tester, FormPlRepository());
      await revealPl(tester, plUnit);
      expect(
        tester.widget<AquaDropdownFormField<bool>>(plUnit).initialValue,
        isTrue,
      );
      await fillPlForm(tester);
      await revealPl(tester, plField('total-price'));
      expect(plText(tester, 'total-price'), '35000.00');
      await revealPl(tester, plField('total'), delta: -180);
      expect(plText(tester, 'total'), '110000');
      await choosePlUnit(tester, 'Rupees');
      expect(plText(tester, 'each-price'), '0.35');
      expect(plText(tester, 'total-price'), '35000.00');
      await enterPl(tester, 'each-price', '0.40');
      expect(plText(tester, 'total-price'), '40000.00');
      await enterPl(tester, 'purchased', '200000');
      await enterPl(tester, 'bonus', '20000');
      await choosePlUnit(tester, 'Paise');
      expect(plText(tester, 'each-price'), '40');
      expect(plText(tester, 'total-price'), '80000.00');
      expect(plReadOnly(tester, 'total-price'), isTrue);
      expect(plField('use-calculated'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PL landed cost includes transport and spreads the saved price over purchased and bonus PL',
    (tester) async {
      await pumpPlForm(tester, FormPlRepository());
      await enterPl(tester, 'purchased', '200000');
      await enterPl(tester, 'bonus', '50000');
      await enterPl(tester, 'each-price', '35');
      await revealPl(tester, plField('total-price'));
      expect(plText(tester, 'total-price'), '70000.00');
      await enterPl(tester, 'transport', '25000');
      await revealPl(tester, plField('effective-price'));
      expect(plText(tester, 'landed-cost'), '95000.00');
      expect(plText(tester, 'effective-price'), '0.38');
      expect(plReadOnly(tester, 'landed-cost'), isTrue);
      expect(plReadOnly(tester, 'effective-price'), isTrue);
      await enterPl(tester, 'bonus', '0');
      await revealPl(tester, plField('effective-price'));
      expect(plText(tester, 'effective-price'), '0.475');
      await enterPl(tester, 'transport', '12500');
      await revealPl(tester, plField('effective-price'));
      expect(plText(tester, 'landed-cost'), '82500.00');
      expect(plText(tester, 'effective-price'), '0.4125');
      await choosePlUnit(tester, 'Rupees');
      expect(plText(tester, 'each-price'), '0.35');
      await revealPl(tester, plField('effective-price'));
      expect(plText(tester, 'effective-price'), '0.4125');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PL save passes quantities, INR price and calculated total with transport separate',
    (tester) async {
      final repository = FormPlRepository();
      await pumpPlForm(tester, repository);
      expect(repository.balanceCalls, 0);
      await fillPlForm(tester);
      await choosePlUnit(tester, 'Paise');
      await tester.tap(plField('save'));
      await tester.pumpAndSettle();
      expect(repository.records, hasLength(1));
      final record = repository.records.single;
      expect(record.farmId, 'farm');
      expect(record.date, storePlToday());
      expect(record.removing, isFalse);
      expect(record.purchasedPl, 100000);
      expect(record.bonusPl, 10000);
      expect(record.totalPl, 110000);
      expect(record.eachPrice, '0.35');
      expect(record.totalPrice, '35000.00');
      expect(record.transportationCharges, '1500.00');
      expect(find.text('PL added to Store.'), findsOneWidget);
      expect(find.text('Open PL Purchase'), findsOneWidget);
    },
  );

  testWidgets('PL additions never query stock balance or offer removal', (
    tester,
  ) async {
    final repository = FormPlRepository()
      ..pendingBalance = Completer<StorePlBalance>();
    await pumpPlForm(tester, repository);
    expect(repository.balanceCalls, 0);
    expect(plField('mode-true'), findsNothing);
    expect(plField('remove-quantity'), findsNothing);
    await fillPlForm(tester);
    await tester.tap(plField('save'));
    await tester.pumpAndSettle();
    expect(repository.records, hasLength(1));
    expect(repository.removals, isEmpty);
    expect(repository.balanceCalls, 0);
    expect(find.text('PL added to Store.'), findsOneWidget);
  });

  testWidgets(
    'failed PL saves keep inputs and request identity; changing the payload gets a new request',
    (tester) async {
      final repository = FormPlRepository()..failures = 2;
      await pumpPlForm(tester, repository);
      await fillPlForm(tester);
      await tester.tap(plField('save'));
      await tester.pumpAndSettle();
      await revealPl(tester, plField('error'));
      expect(
        find.text('Could not save PL details. Please try again.'),
        findsOneWidget,
      );
      expect(plText(tester, 'transport'), '1500');
      await tester.tap(plField('save'));
      await tester.pumpAndSettle();
      expect(repository.requests[0], repository.requests[1]);
      await enterPl(tester, 'transport', '1600');
      await tester.tap(plField('save'));
      await tester.pumpAndSettle();
      expect(repository.requests[2], isNot(repository.requests[1]));
      expect(repository.records.last.transportationCharges, '1600.00');
    },
  );

  testWidgets(
    'pending PL save locks fields, category selection and repeated saves',
    (tester) async {
      final repository = FormPlRepository()..pendingSave = Completer<void>();
      await pumpPlForm(tester, repository);
      await fillPlForm(tester);
      await tester.tap(plField('save'));
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      expect(tester.widget<FilledButton>(plField('save')).onPressed, isNull);
      expect(
        tester.widget<TextFormField>(plField('transport')).enabled,
        isFalse,
      );
      final category = find.byKey(const ValueKey('store-category-PL Purchase'));
      await revealPl(tester, category, delta: -180);
      expect(
        tester.widget<AquaDropdownFormField<String>>(category).onChanged,
        isNull,
      );
      expect(repository.records, hasLength(1));
      repository.pendingSave!.complete();
      await tester.pumpAndSettle();
      expect(repository.records, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'drafts survive switching Store categories and currency input errors preserve selected unit',
    (tester) async {
      await pumpPlForm(tester, FormPlRepository());
      await enterPl(tester, 'purchased', '12345');
      await enterPl(tester, 'each-price', 'bad');
      await choosePlUnit(tester, 'Rupees');
      expect(
        tester.widget<AquaDropdownFormField<bool>>(plUnit).initialValue,
        isTrue,
      );
      await chooseStoreCategory(tester, 'Other');
      await chooseStoreCategory(tester, 'PL Purchase');
      await revealPl(tester, plField('purchased'), delta: -180);
      expect(plText(tester, 'purchased'), '12345');
      expect(plField('mode-true'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('PL additions wait for access and allow Store write managers', (
    tester,
  ) async {
    final permission = Completer<StoreAccess>();
    final repository = FormPlRepository();
    await pumpPlForm(tester, repository, access: () => permission.future);
    expect(plField('purchased'), findsOneWidget);
    expect(tester.widget<FilledButton>(plField('save')).onPressed, isNull);
    expect(plField('mode-true'), findsNothing);
    permission.complete(const StoreAccess(canAdd: true, canRemove: false));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(plField('save')).onPressed, isNotNull);
    await fillPlForm(tester);
    await tester.tap(plField('save'));
    await tester.pumpAndSettle();
    expect(repository.records, hasLength(1));
    expect(repository.removals, isEmpty);
    expect(repository.balanceCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'PL compact fields fit a narrow phone with larger text and invalid counts cannot save',
    (tester) async {
      await tester.runAsync(() async {
        final fonts = FontLoader('Noto Sans');
        fonts.addFont(
          Future.value(
            ByteData.sublistView(
              await File('assets/fonts/NotoSans-Regular.ttf').readAsBytes(),
            ),
          ),
        );
        await fonts.load();
      });
      final repository = FormPlRepository();
      await pumpPlForm(tester, repository, width: 320, scale: 1.4);
      await enterPl(tester, 'purchased', '1.5');
      await enterPl(tester, 'bonus', '-1');
      await enterPl(tester, 'each-price', '35');
      await enterPl(tester, 'transport', '12.345');
      await tester.tap(plField('save'));
      await tester.pumpAndSettle();
      expect(repository.records, isEmpty);
      await revealPl(tester, plField('purchased'), delta: -180);
      expect(
        find.text('Enter a whole PL count from 0 to $storePlMaximumQuantity.'),
        findsWidgets,
      );
      await enterPl(tester, 'purchased', '100000');
      await enterPl(tester, 'bonus', '0');
      await enterPl(tester, 'transport', '12.34');
      await revealPl(tester, plField('purchased'), delta: -180);
      await revealPl(tester, plUnit);
      final paise = tester.renderObject<RenderParagraph>(
        find.text('Paise').last,
      );
      expect(
        paise.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 5),
        ),
        hasLength(1),
      );
      await choosePlUnit(tester, 'Rupees');
      expect(plText(tester, 'each-price'), '0.35');
      expect(tester.takeException(), isNull);
    },
  );

  if (Platform.environment['BLUETRACE_CAPTURE_PL_PURCHASE'] == '1') {
    testWidgets('capture implemented PL Purchase form', (tester) async {
      await tester.runAsync(() async {
        final fonts = FontLoader('Noto Sans');
        for (final weight in ['Regular', 'Bold']) {
          fonts.addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
                ).readAsBytes(),
              ),
            ),
          );
        }
        await fonts.load();
        final icons = FontLoader('MaterialIcons');
        icons.addFont(
          Future.value(
            ByteData.sublistView(
              await File(
                '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytes(),
            ),
          ),
        );
        await icons.load();
      });
      final boundary = GlobalKey();
      await pumpPlForm(tester, FormPlRepository(), boundary: boundary);
      await enterPl(tester, 'purchased', '200000');
      await enterPl(tester, 'bonus', '50000');
      await enterPl(tester, 'each-price', '35');
      await enterPl(tester, 'transport', '25000');
      Future<void> capture(String name) async {
        await tester.runAsync(() async {
          final picture =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(
            Platform.environment['PL_PURCHASE_CAPTURE_DIRECTORY'] ??
                '../../preview/pl-landed-cost-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        });
      }

      await revealPl(tester, find.text('Date'), delta: -180);
      await capture('add-pl-top');
      await revealPl(tester, plField('effective-price'));
      await capture('add-pl-prices');
      await choosePlUnit(tester, 'Paise');
      await capture('add-pl-paise');
      expect(tester.takeException(), isNull);
    });
  }
}
