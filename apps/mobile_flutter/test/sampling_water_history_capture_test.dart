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
    'stocking_date': '2025-07-05',
    'closed_at': '2025-10-18',
    'harvest_date': '2025-10-18',
  },
  'feeds': [],
  'applications': [],
  'counts': [
    for (final (day, count, weight, quantity) in [
      (18, 30, 100, 3),
      (14, 35, 200, 7),
      (10, 40, 100, 4),
      (6, 50, 100, 5),
    ])
      {
        'sample_date': '2025-10-${day.toString().padLeft(2, '0')}',
        'count_value': count,
        'sample_weight': weight,
        'sample_quantity': quantity,
        'notes': day == 18 ? 'Before harvest' : '',
      },
  ],
  'water_reports': [
    {
      'report_date': '2025-10-18',
      'days_of_culture': 105,
      'ph_morning': 7.8,
      'ph_evening': 8.1,
      'dissolved_oxygen': 5.2,
      'salinity': 20,
      'temperature': 28.4,
      'total_alkalinity': 140,
      'calcium': 160,
      'magnesium': 500,
      'potassium': 12,
      'total_ammonia': .2,
      'nitrites': .1,
      'ammonia_basis': 'nitrogen',
      'nitrite_basis': 'nitrogen',
      'notes': 'Morning water sample.',
    },
    {
      'report_date': '2025-10-14',
      'days_of_culture': 101,
      'ph_morning': 7.7,
      'ph_evening': 8.0,
      'dissolved_oxygen': 5.0,
      'salinity': 19,
      'temperature': 29.0,
      'total_alkalinity': 135,
      'calcium': 150,
      'magnesium': 480,
      'total_ammonia': .15,
      'nitrites': .08,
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
    'sampling',
    'sampling-narrow',
    'sampling-large',
    'water',
    'water-narrow',
    'water-large',
  ]) {
    testWidgets(
      'capture implemented Sampling and Water $mode',
      (tester) async {
        final previousShadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = previousShadows);
        final large = mode.endsWith('large');
        tester.view.physicalSize = Size(
          mode.contains('-') ? 360 : 390,
          mode == 'water' ? 1400 : 1000,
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
        final water = mode.startsWith('water');
        final tab = find.text(water ? 'Water Reports' : 'Sampling').first;
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        await tester.tap(tab);
        await tester.pumpAndSettle();
        if (water) {
          expect(find.text('Parameter'), findsOneWidget);
        } else {
          expect(find.text('Sample wt'), findsNothing);
          expect(find.text('Date / DOC'), findsWidgets);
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
            '../../preview/sampling-water-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          rendered.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        debugDisableShadows = previousShadows;
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_SAMPLING_WATER'] != '1',
    );
  }
}
