import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/features/farmer/pond_cycle_overview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cycle_overview_slides_test.dart' as fixtures;

Future<void> _fonts(WidgetTester tester) => tester.runAsync(() async {
  final text = FontLoader('Noto Sans');
  for (final weight in ['Regular', 'Bold']) {
    text.addFont(
      Future.value(
        ByteData.sublistView(
          await File(
            '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
          ).readAsBytes(),
        ),
      ),
    );
  }
  await text.load();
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
    'overview',
    'overview-economics',
    'overview-feed',
    'overview-large-text',
  ]) {
    testWidgets(
      'capture implemented cycle $mode',
      (tester) async {
        final large = mode == 'overview-large-text';
        tester.view.physicalSize = Size(large ? 320 : 390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _fonts(tester);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          fixtures.overviewApp(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PondCycleOverviewScreen(
                          pondId: 'pond-a',
                          cycleId: 'old-crop',
                        ),
                      ),
                    ),
                    child: const Text('Open selected cycle'),
                  ),
                ),
              ),
            ),
            boundary: boundary,
            textScale: large ? 1.5 : 1,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open selected cycle'));
        await tester.pumpAndSettle();
        expect(fixtures.selectedPage(tester), 0);
        expect(find.text('1,00,000'), findsOneWidget);
        if (mode == 'overview-feed') {
          await tester.drag(find.byType(TabBarView), const Offset(-340, 0));
          await tester.pumpAndSettle();
          expect(fixtures.selectedPage(tester), 1);
          expect(find.text('Total Feed Used'), findsOneWidget);
        } else if (mode == 'overview-economics' || large) {
          await tester.ensureVisible(
            find.byKey(const ValueKey('cycle-overview-result')),
          );
          await tester.pumpAndSettle();
          expect(find.text('Profit/Loss').hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final target = Directory('../../preview/cycle-overview-implemented')
            ..createSync(recursive: true);
          await File(
            '${target.path}/$mode.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        await tester.pumpWidget(const SizedBox());
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_CYCLE_OVERVIEW'] != '1',
    );
  }
}
