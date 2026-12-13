import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider, pondHistoryProvider;
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PondCycleArchive _archive() => PondCycleArchive.fromJson({
  'cycle': {
    'id': 'review-cycle',
    'pond_id': 'pond-a',
    'cycle_number': 7,
    'stocking_date': '2025-07-05',
    'closed_at': '2025-10-18',
    'harvest_date': '2025-10-18',
  },
  'feeds': [
    {
      'feed_date': '2025-10-17',
      'session_number': 1,
      'quantity_kg': 3000,
      'product_name': 'Grower feed',
      'unit_price_snapshot': 100,
      'cost_snapshot': 300000,
    },
  ],
  'applications': [
    for (final (name, category, quantity, amount) in [
      ('Bacillus probiotic', 'probiotics', 120, 24000),
      ('Mineral mix', 'minerals', 150, 18000),
      ('Vitamin supplement', 'supplements', 60, 12000),
      ('Pond treatment', 'chemicals', 80, 16000),
    ])
      {
        'treatment_date': '2025-10-12',
        'display_name': name,
        'category': category,
        'quantity': quantity,
        'unit': 'kg',
        'amount': amount,
      },
  ],
  'expenses': [
    {
      'expense_date': '2025-07-05',
      'category': 'PL purchase',
      'description': 'PL purchase invoice',
      'amount': 100000,
    },
    {
      'expense_date': '2025-07-05',
      'category': 'Transportation',
      'description': 'PL transportation',
      'amount': 10000,
    },
    {
      'expense_date': '2025-10-10',
      'category': 'Electricity',
      'description': 'Aerator electricity',
      'amount': 20000,
    },
    {
      'expense_date': '2025-10-08',
      'category': 'Other expenses',
      'description': 'Labour and pond maintenance',
      'amount': 29000,
    },
  ],
  'harvests': [
    for (final (day, partial, kg, count, price, revenue) in [
      (10, true, 250, 50, 300, 75000),
      (14, true, 400, 40, 330, 132000),
      (18, false, 1850, 30, 360, 666000),
    ])
      {
        'harvest_date': '2025-10-$day',
        'created_at': '2025-10-${day}T12:00:00Z',
        'is_partial': partial,
        'weight_kg': kg,
        'count_per_kg': count,
        'price_per_kg': price,
        'total_price': revenue,
        'buyer_name': partial ? null : 'Coastal Seafoods',
      },
  ],
  'financials': {
    'seed_and_transport_rupees': 110000,
    'other_manual_expenses_rupees': 49000,
    'total_feed_kg': 3000,
    'total_feed_cost_rupees': 300000,
    'application_expenses_rupees': 70000,
    'realized_harvest_revenue_rupees': 873000,
    'total_expenditure': 529000,
    'costs_complete': true,
    'has_unpriced_harvests': false,
  },
}, 'pond-a');

Future<void> _loadFonts(WidgetTester tester) => tester.runAsync(() async {
  final font = FontLoader('Noto Sans');
  for (final weight in ['Regular', 'Bold']) {
    font.addFont(
      Future.value(
        ByteData.sublistView(
          await File(
            '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
          ).readAsBytes(),
        ),
      ),
    );
  }
  await font.load();
  await (FontLoader('MaterialIcons')..addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/home/kumar/development_flutter/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes(),
          ),
        ),
      ))
      .load();
});

void main() {
  for (final mode in [
    'harvest',
    'expenses',
    'harvest-large',
    'expenses-large',
  ]) {
    testWidgets(
      'capture implemented $mode',
      (tester) async {
        final large = mode.endsWith('large');
        final expense = mode.startsWith('expenses');
        final previousShadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = previousShadows);
        tester.view.physicalSize = Size(
          large ? 320 : 390,
          expense ? (large ? 3200 : 1900) : 1700,
        );
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = large ? 1.5 : 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _loadFonts(tester);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              pondsProvider.overrideWith(
                (ref) async => const [
                  PondSummary(
                    id: 'pond-a',
                    name: 'Pond A1',
                    species: Species.vannamei,
                    doc: 105,
                    todayFeedKg: 0,
                    latestCount: 30,
                    countAgeDays: 0,
                    estimatedBiomassKg: null,
                    status: DataStatus.good,
                  ),
                ],
              ),
              pondCycleHistoryProvider((
                pondId: 'pond-a',
                cycleId: 'review-cycle',
              )).overrideWith((ref) async => _archive()),
              pondHistoryProvider.overrideWith(
                (ref, pondId) async => throw StateError(
                  'Selected history must load its archived records',
                ),
              ),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light,
                home: PondHistoryDetailScreen(
                  pondId: 'pond-a',
                  cycleId: 'review-cycle',
                  initialIndex: expense ? 7 : 6,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (expense) {
          expect(find.text('₹3,44,000.00'), findsOneWidget);
          expect(find.text('Partial Harvest 1'), findsOneWidget);
        } else {
          expect(find.text('Full Harvest'), findsOneWidget);
          expect(find.text('Partial Harvest 2'), findsOneWidget);
        }
        final lastContent = expense
            ? find.text('Total revenue - total expenses')
            : find.byKey(const ValueKey('harvest-record-0'));
        tester.view.physicalSize = Size(
          large ? 320 : 390,
          tester.getBottomRight(lastContent).dy + 30,
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final rendered =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await rendered.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(
            '../../preview/pond-history-refinements-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          rendered.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        debugDisableShadows = previousShadows;
      },
      skip:
          Platform.environment['BLUETRACE_CAPTURE_HISTORY_REFINEMENTS'] != '1',
    );
  }
}
