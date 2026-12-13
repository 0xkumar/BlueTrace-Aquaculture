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
    'id': 'old-crop',
    'pond_id': 'pond-a',
    'cycle_number': 7,
    'stocking_date': '2025-10-05',
    'closed_at': '2025-10-18',
    'harvest_date': '2025-10-18',
    'check_tray_count': 4,
  },
  'feeds': [],
  'applications': [],
  'counts': [],
  'trays': [
    for (final (day, feed, minutes, readings) in [
      (18, 3, 90, ['EMPTY', 'FEW', 'EMPTY', 'LOT']),
      (18, 2, 90, ['EMPTY', 'EMPTY', 'FEW', 'EMPTY']),
      (18, 2, 75, ['FEW', 'FEW', 'FEW', 'EMPTY']),
      (17, 4, 120, ['EMPTY', 'EMPTY', 'EMPTY', 'FEW']),
      (11, 1, 60, ['FEW', 'EMPTY', 'EMPTY', 'EMPTY']),
    ])
      {
        'feeding_date': '2025-10-${day.toString().padLeft(2, '0')}',
        'feed_number': feed,
        'check_after_minutes': minutes,
        'readings': readings,
      },
  ],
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
    'standard',
    'narrow',
    'large-text',
    'week-menu',
    'week-1',
  ]) {
    testWidgets(
      'capture implemented weekly Check Tray $mode',
      (tester) async {
        final previousShadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = previousShadows);
        final large = mode == 'large-text';
        tester.view.physicalSize = Size(
          mode == 'narrow' || large ? 360 : 390,
          mode == 'standard' ? 1300 : 1000,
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
                    doc: 20,
                    todayFeedKg: 99,
                    latestCount: null,
                    countAgeDays: null,
                    estimatedBiomassKg: null,
                    status: DataStatus.good,
                  ),
                ],
              ),
              pondCycleHistoryProvider((
                pondId: 'pond-a',
                cycleId: 'old-crop',
              )).overrideWith((ref) async => _archive()),
              pondHistoryProvider.overrideWith(
                (ref, pondId) async => throw StateError(
                  'Selected-cycle screen must not load current history',
                ),
              ),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light,
                home: const PondHistoryDetailScreen(
                  pondId: 'pond-a',
                  cycleId: 'old-crop',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Check Tray Records').first);
        await tester.tap(find.text('Check Tray Records').first);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('tray-history-week-filter')),
          findsOneWidget,
        );
        if (mode == 'week-menu' || mode == 'week-1') {
          await tester.tap(
            find.byKey(const ValueKey('tray-history-week-filter')),
          );
          await tester.pumpAndSettle();
        }
        if (mode == 'week-1') {
          await tester.tap(
            find.byKey(const ValueKey('tray-history-week-option-2025-10-05')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('tray-history-table-2025-10-11')),
            findsOneWidget,
          );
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
            '../../preview/check-tray-all-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          rendered.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        debugDisableShadows = previousShadows;
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_CHECK_TRAY_HISTORY'] != '1',
    );
  }
}
