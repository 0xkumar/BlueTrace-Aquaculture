// Opt-in native screenshots of implemented screens, using synthetic demo data.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/features/support/community_screens.dart';
import 'package:aqualedger_mobile/features/support/expert_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support_redesign_test_support.dart';

Future<void> _loadFonts(WidgetTester tester) async {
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final scenes = <String, (Widget, String)>{
    'farm-guide': (const SafetyEventsScreen(), '/farmer/events-safety'),
    'ask-expert': (const CommunityFeedScreen(), '/farmer/ask-expert'),
    'ask-question': (const CommunityComposeScreen(), '/farmer/ask-expert/new'),
  };
  for (final scene in scenes.entries) {
    testWidgets(
      'capture implemented ${scene.key}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _loadFonts(tester);
        await seedSupportDiscussions();
        final boundary = GlobalKey();
        await tester.pumpWidget(
          supportTestApp(
            screen: scene.value.$1,
            path: scene.value.$2,
            wrap: (child) => RepaintBoundary(key: boundary, child: child),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('../../preview/support-pages-implemented')
            ..createSync(recursive: true);
          await File(
            '${directory.path}/${scene.key}.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      },
      skip: Platform.environment['BLUETRACE_CAPTURE_SUPPORT_PAGES'] != '1',
    );
  }
}
