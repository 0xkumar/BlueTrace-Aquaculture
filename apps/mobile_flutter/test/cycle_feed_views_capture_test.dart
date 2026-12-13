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
    'closed_at': '2025-10-11',
    'harvest_date': '2025-10-11',
    'total_feed_kg': 240,
  },
  'feeds': [
    for (final (date, session, product, quantity) in [
      ('2025-10-11', 1, 'Avanthi 3S', 6.0),
      ('2025-10-11', 2, 'Avanthi 3P', 7.0),
      ('2025-10-11', 3, 'CP 7703-S', 8.0),
      ('2025-10-11', 4, 'Avanthi 3P', 9.0),
      ('2025-10-11', 5, 'Avanthi 3P', 5.0),
      ('2025-10-10', 1, 'Avanthi 3S', 5.0),
      ('2025-10-10', 2, 'Avanthi 3P', 6.0),
      ('2025-10-10', 3, 'Avanthi 3S', 7.0),
      ('2025-10-10', 4, 'Avanthi 3P', 8.0),
      ('2025-10-09', 1, 'Avanthi 3S', 4.0),
      ('2025-10-09', 2, 'Avanthi 3P', 5.0),
      ('2025-10-09', 3, 'Avanthi 3S', 6.0),
      ('2025-10-09', 4, 'Avanthi 3P', 7.0),
      ('2025-10-08', 1, 'Avanthi 3S', 6.2),
      ('2025-10-08', 1, 'Avanthi 3P', 3.8),
      ('2025-10-08', 2, 'Avanthi 3S', 8.0),
      ('2025-10-08', 3, 'Avanthi 3P', 9.0),
      ('2025-10-08', 4, 'Avanthi 3P', 10.0),
    ])
      {
        'feed_date': date,
        'session_number': session,
        'display_name_snapshot': product,
        'quantity_kg': quantity,
      },
  ],
  'applications': [],
  'counts': [],
  'transfers': [
    {
      'destination_pond_id': 'pond-a',
      'shift_date': '2025-10-05',
      'other_pond_name': 'Nursery',
      'inherited_feed_kg': 120,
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
    'general',
    'general-full',
    'general-week-totals',
    'detailed',
    'detailed-full',
    'detailed-totals',
    'filter-open',
    'detailed-large-text',
  ]) {
    testWidgets(
      'capture implemented cycle Feed Record $mode',
      (tester) async {
        final previousShadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = previousShadows);
        final large = mode == 'detailed-large-text';
        tester.view.physicalSize = Size(
          large ? 360 : 390,
          mode.endsWith('full') ? 1300 : 844,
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
        expect(find.text('240 kg'), findsOneWidget);
        if (mode.startsWith('detailed')) {
          await tester.tap(
            find.byKey(const ValueKey('feed-history-view-filter')),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('feed-history-view-detailed')),
          );
          await tester.pumpAndSettle();
        }
        if (mode == 'filter-open') {
          await tester.tap(
            find.byKey(const ValueKey('feed-history-view-filter')),
          );
          await tester.pumpAndSettle();
        }
        // Keep the compact product summary and weekly total in the
        // screenshot, with the normal-size captures retaining the page header.
        if (large || mode.endsWith('totals')) {
          await tester.ensureVisible(
            find.byKey(const ValueKey('feed-history-week-total-2025-10-05')),
          );
          await tester.pumpAndSettle();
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
            '../../preview/corrected-unified-feed-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          rendered.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        debugDisableShadows = previousShadows;
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_CYCLE_FEED_VIEWS'] != '1',
    );
  }
}
