import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_overview_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_organization_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_organization.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show FarmerPondsScreen, pondsProvider;
import 'package:aqualedger_mobile/features/farmer/pond_cycle_overview_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_cycles_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_browser_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final page in [
    'ponds',
    'filters',
    'blocks',
    'block-ponds',
    'cycles',
    'overview',
    'feed',
  ]) {
    testWidgets(
      'capture implemented Pond History $page',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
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
          final icons = FontLoader('MaterialIcons')
            ..addFont(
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
        final cycleRow = {
          'id': 'old',
          'pond_id': 'pond-a',
          'cycle_number': 7,
          'stocking_date': '2026-05-04',
          'closed_at': '2026-09-20',
          'closed_date': '2026-09-20',
          'harvest_date': '2026-09-19',
          'total_seed': 250000,
          'hatchery_name': 'Coastal Hatchery',
          'species': 'VANNAMEI',
          'check_tray_count': 4,
          'total_feed_kg': 4200,
          'total_harvest_kg': 3200,
        };
        final cycle = PondCycle.fromRow(cycleRow);
        final data = PondCycleArchive.fromJson({
          'cycle': cycleRow,
          'feeds': [
            {'feed_date': '2026-09-19', 'session_number': 1, 'quantity_kg': 25},
            {'feed_date': '2026-09-19', 'session_number': 2, 'quantity_kg': 25},
            {'feed_date': '2026-09-18', 'session_number': 1, 'quantity_kg': 30},
          ],
          'applications': [],
          'counts': [],
          'financials': {
            'seed_and_transport_rupees': 95000,
            'other_manual_expenses_rupees': 40000,
            'total_feed_kg': 4200,
            'total_feed_cost_rupees': 315000,
            'application_expenses_rupees': 30000,
            'realized_harvest_revenue_rupees': 960000,
            'total_expenditure': 480000,
          },
        }, 'pond-a');
        final boundary = GlobalKey();
        final screen = switch (page) {
          'ponds' || 'filters' || 'blocks' => const PondHistoryBrowserScreen(),
          'block-ponds' => const FarmerPondsScreen.block(
            blockId: 'north',
            blockName: 'North block',
            historyOnly: true,
          ),
          'cycles' => const PondCyclesScreen(pondId: 'pond-a'),
          'overview' => const PondCycleOverviewScreen(
            pondId: 'pond-a',
            cycleId: 'old',
          ),
          _ => const PondHistoryDetailScreen(pondId: 'pond-a', cycleId: 'old'),
        };
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              pondOrganizationProvider.overrideWith(
                (ref) async => const PondOrganization(
                  blocks: [
                    PondBlock(
                      id: 'north',
                      name: 'North block',
                      pondIds: {'pond-a', 'pond-b'},
                    ),
                    PondBlock(
                      id: 'nursery',
                      name: 'Nursery block',
                      pondIds: {'pond-c'},
                    ),
                  ],
                ),
              ),
              pondsProvider.overrideWith(
                (ref) async => const [
                  PondSummary(
                    id: 'pond-a',
                    name: 'Test 1',
                    species: Species.vannamei,
                    doc: 22,
                    todayFeedKg: 25,
                    latestCount: null,
                    countAgeDays: null,
                    estimatedBiomassKg: null,
                    status: DataStatus.good,
                  ),
                  PondSummary(
                    id: 'pond-b',
                    name: 'Test 2',
                    species: Species.vannamei,
                    doc: 0,
                    todayFeedKg: 0,
                    latestCount: null,
                    countAgeDays: null,
                    estimatedBiomassKg: null,
                    status: DataStatus.unstocked,
                    cycleClosed: true,
                    areaSquareMeters: 8093.7128448,
                  ),
                  PondSummary(
                    id: 'pond-c',
                    name: 'Nursery',
                    species: Species.vannamei,
                    doc: 0,
                    todayFeedKg: 0,
                    latestCount: null,
                    countAgeDays: null,
                    estimatedBiomassKg: null,
                    status: DataStatus.unstocked,
                    areaSquareMeters: 4046.8564224,
                  ),
                ],
              ),
              quickPondsProvider.overrideWith(
                (ref) async => const [
                  QuickPond({
                    'id': 'pond-a',
                    'name': 'Test 1',
                    'farm_id': 'farm-a',
                    'farms': {'name': 'Blue Farm'},
                    'stocking_date': '2026-10-01',
                    'purchased_pl': 250000,
                  }),
                  QuickPond({
                    'id': 'pond-b',
                    'name': 'Test 2',
                    'farm_id': 'farm-a',
                    'farms': {'name': 'Blue Farm'},
                    'status': 'CLOSED',
                    'stocking_date': '2026-04-01',
                    'purchased_pl': 200000,
                  }),
                  QuickPond({
                    'id': 'pond-c',
                    'name': 'Nursery',
                    'farm_id': 'farm-b',
                    'farms': {'name': 'Coastal Farm'},
                  }),
                ],
              ),
              pondCyclesProvider('pond-a').overrideWith(
                (ref) async => [
                  PondCycle.fromRow({
                    'id': 'current',
                    'cycle_number': 8,
                    'stocking_date': '2026-10-01',
                    'total_seed': 250000,
                  }),
                  cycle,
                  PondCycle.fromRow({
                    'id': 'older',
                    'cycle_number': 6,
                    'stocking_date': '2025-10-01',
                    'closed_at': '2026-02-12',
                    'harvest_date': '2026-02-10',
                    'total_seed': 200000,
                  }),
                  PondCycle.fromRow({
                    'id': 'oldest',
                    'cycle_number': 5,
                    'stocking_date': '2025-04-03',
                    'closed_at': '2025-08-16',
                    'harvest_date': '2025-08-15',
                    'total_seed': 200000,
                  }),
                ],
              ),
              pondCycleHistoryProvider((
                pondId: 'pond-a',
                cycleId: 'old',
              )).overrideWith((ref) async => data),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light,
                home: screen,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (page == 'filters' || page == 'blocks') {
          await tester.tap(find.byKey(const ValueKey('pond-list-filter')));
          await tester.pumpAndSettle();
          if (page == 'blocks') {
            await tester.tap(find.byKey(const ValueKey('pond-filter-blocks')));
            await tester.pumpAndSettle();
          }
        }
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final rendered =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await rendered.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(
            '../../preview/pond-cycles-year-only-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$page.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          rendered.dispose();
        });
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_POND_HISTORY'] != '1',
    );
  }
}
