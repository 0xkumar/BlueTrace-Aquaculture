import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_cycle_history_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart'
    show pondsProvider, pondHistoryProvider;
import 'package:aqualedger_mobile/features/farmer/pond_history_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_history_tables.dart';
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
  'microbiology_reports': [
    {
      'report_date': '2025-10-18',
      'yellow_colonies': 12.5,
      'green_colonies': 3,
      'total_vibrio_count': 15.5,
      'total_bacteria_count': 340,
      'notes': 'Laboratory report saved for this cycle.',
    },
    {
      'report_date': '2025-10-14',
      'yellow_colonies': 8,
      'green_colonies': 0,
      'total_vibrio_count': 8,
      'total_bacteria_count': null,
    },
    {
      'report_date': '2025-10-10',
      'yellow_colonies': 6,
      'green_colonies': 2,
      'total_vibrio_count': 8,
      'total_bacteria_count': 250,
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
  for (final large in [false, true]) {
    final mode = large ? 'microbiology-large' : 'microbiology';
    testWidgets(
      'capture implemented $mode report screen',
      (tester) async {
        final oldShadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = oldShadows);
        tester.view.physicalSize = Size(large ? 320 : 390, large ? 1100 : 1000);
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
                    todayFeedKg: 0,
                    latestCount: null,
                    countAgeDays: null,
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
                  'Selected-cycle history must not load the current cycle.',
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
                  cycleId: 'review-cycle',
                  initialIndex: 5,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PondMicrobiologyMatrix), findsOneWidget);
        expect(find.text('Parameter'), findsOneWidget);
        expect(find.text('18 Oct 25\nDOC 105'), findsOneWidget);
        expect(find.text('14 Oct 25\nDOC 101'), findsOneWidget);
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
            '../../preview/pond-history-refinements-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          rendered.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        debugDisableShadows = oldShadows;
      },
      skip:
          Platform.environment['BLUETRACE_CAPTURE_MICROBIOLOGY_HISTORY'] != '1',
    );
  }
}
