// Opt-in screenshots of implemented widgets with synthetic, locally stored data.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/features/farmer/farmer_screens.dart';
import 'package:aqualedger_mobile/features/farmer/nursery_shifting_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'selected_pond_ui_test_support.dart';

Future<void> _fonts(WidgetTester tester) async {
  await tester.runAsync(() async {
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
}

void main() {
  final enabled =
      Platform.environment['BLUETRACE_CAPTURE_SELECTED_POND_UI'] == '1';
  for (final page in [
    'pond-insights',
    'pond-insights-costs',
    'nursery-shifting',
    'nursery-review',
    'profile',
  ]) {
    testWidgets('capture implemented $page', (tester) async {
      await _fonts(tester);
      await seedSelectedPondUi();
      final (screen, path) = page.startsWith('pond-insights')
          ? (
              const PondInsightsScreen(pondId: selectedSourcePond),
              '/farmer/pond/$selectedSourcePond/insights',
            )
          : page == 'profile'
          ? (const FarmerProfileScreen(), '/farmer/profile')
          : (
              const NurseryShiftingScreen(pondId: selectedSourcePond),
              '/farmer/pond/$selectedSourcePond/nursery-shifting',
            );
      final key = GlobalKey();
      await pumpSelectedPondPage(
        tester,
        screen: screen,
        path: path,
        captureBoundary: key,
      );
      if (page == 'pond-insights-costs') {
        final list = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        list.position.jumpTo(list.position.maxScrollExtent);
        await tester.pumpAndSettle();
      } else if (page == 'nursery-shifting' || page == 'nursery-review') {
        await selectExistingNurseryPond(tester);
        if (page == 'nursery-shifting') {
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
        }
        if (page == 'nursery-review') {
          await tester.ensureVisible(
            find.byKey(const ValueKey('review-nursery-shift')),
          );
          await tester.tap(find.byKey(const ValueKey('review-nursery-shift')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('confirm-nursery-shift')),
            findsOneWidget,
          );
        }
      }
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final directory = Directory(
          '../../preview/selected-pond-ui-implemented',
        )..createSync(recursive: true);
        await File(
          '${directory.path}/$page.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }, skip: !enabled);
  }
}
