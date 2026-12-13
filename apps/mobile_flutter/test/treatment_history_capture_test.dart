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
  },
  'feeds': [],
  'applications': [
    for (final (date, name, quantity, unit) in [
      ('2025-10-11', 'Mineral mix', 2, 'kg'),
      ('2025-10-11', 'Probiotic', 500, 'g'),
      ('2025-10-10', 'Zeolite', 25, 'kg'),
      ('2025-10-09', 'Organic acid', 1, 'L'),
      ('2025-10-07', 'Water & soil probiotic blend', 750, 'g'),
      ('2025-10-06', 'Dolomite', 15, 'kg'),
    ])
      {
        'treatment_date': date,
        'display_name_snapshot': name,
        'quantity': quantity,
        'unit': unit,
      },
  ],
  'counts': [],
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
  for (final mode in ['standard', 'narrow', 'large-text']) {
    testWidgets(
      'capture implemented Treatment Record $mode',
      (tester) async {
        final previousShadows = debugDisableShadows;
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = previousShadows);
        final large = mode == 'large-text';
        tester.view.physicalSize = Size(mode == 'standard' ? 390 : 360, 844);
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
        await tester.tap(find.text('Treatment').first);
        await tester.pumpAndSettle();
        expect(find.text('Date / DOC'), findsOneWidget);
        expect(find.text('Application Name'), findsOneWidget);
        expect(find.text('Quantity'), findsOneWidget);
        if (large) {
          await tester.ensureVisible(find.text('15 kg'));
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
            '../../preview/treatment-history-implemented',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          rendered.dispose();
        });
        await tester.pumpWidget(const SizedBox());
        debugDisableShadows = previousShadows;
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_TREATMENT_HISTORY'] != '1',
    );
  }
}
