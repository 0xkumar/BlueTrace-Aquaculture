import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';
import 'package:aqualedger_mobile/features/farmer/create_pond_block_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_record_forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'record_form_test_support.dart';

void main() {
  if (Platform.environment['BLUETRACE_CAPTURE_FORM_SIZING'] != '1') return;
  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
    for (final scene in ['harvest', 'block']) {
      testWidgets('capture compact $scene at $width and $scale', (t) async {
        seedRecordPond();
        t.view.physicalSize = Size(width, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.runAsync(() async {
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
        final boundary = GlobalKey();
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              appRepositoryProvider.overrideWithValue(DemoAppRepository()),
              quickInputRepositoryProvider.overrideWithValue(
                QuickInputRepository(demo: true),
              ),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AquaTheme.light,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: scene == 'block'
                    ? CreatePondBlockScreen(
                        ponds: const [
                          PondSummary(
                            id: 'pond',
                            name: 'Pond 1',
                            species: Species.vannamei,
                            doc: 0,
                            todayFeedKg: 0,
                            latestCount: null,
                            countAgeDays: null,
                            estimatedBiomassKg: null,
                            status: DataStatus.unstocked,
                          ),
                        ],
                        blocks: const [],
                        onCreate: (_, _) async {},
                      )
                    : Scaffold(
                        appBar: AppBar(title: const Text('Harvest & Partial')),
                        body: QuickRecordForm(
                          pond: testRecordPond(),
                          kind: QuickInputKind.harvest,
                        ),
                      ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        if (scene == 'block') {
          final normal = t
              .getSize(find.byKey(const ValueKey('create-block-name')))
              .height;
          final search = t
              .getSize(find.byKey(const ValueKey('create-block-search')))
              .height;
          expect(search, greaterThan(normal));
          if (scale == 1) {
            expect(normal, 40);
            expect(search, 48);
          }
        } else {
          if (scale == 1) {
            expect(
              t
                  .getSize(
                    find.byKey(const ValueKey('quick-record-harvest weight')),
                  )
                  .height,
              40,
            );
          }
        }
        expect(t.takeException(), isNull);
        await t.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory(
            Platform.environment['BLUETRACE_FORM_CAPTURE_DIRECTORY'] ??
                '../../preview/form-sizing-implemented-20261203',
          )..createSync(recursive: true);
          await File(
            '${directory.path}/$scene-${width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      });
    }
  }
}
