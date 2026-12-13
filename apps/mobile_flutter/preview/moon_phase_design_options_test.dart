// Native Flutter capture harness for concept previews; no production edits.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/lunar_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'moon_phase_design_options.dart';

const _folder = '../../preview/moon-phase-design-ideas-20261211';
bool _fontsReady = false;

Future<void> _fonts(WidgetTester t) async {
  if (_fontsReady) return;
  await t.runAsync(() async {
    for (final (family, asset) in [
      ('Manrope', 'Manrope-Variable.ttf'),
      ('Noto Sans Telugu', 'NotoSansTelugu-Bold.ttf'),
    ]) {
      final loader = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/$asset'));
      await loader.load();
    }
  });
  _fontsReady = true;
}

Future<void> _render(
  WidgetTester t,
  Widget child,
  String file, {
  double width = 390,
  double scale = 1,
}) async {
  t.view.physicalSize = Size(width, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await _fonts(t);
  final boundary = GlobalKey();
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AquaTheme.light,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: RepaintBoundary(
              key: boundary,
              child: ColoredBox(color: AquaColors.background, child: child),
            ),
          ),
        ),
      ),
    ),
  );
  await t.runAsync(
    () => precacheImage(
      const AssetImage('assets/images/moon-albedo-nasa.jpg'),
      t.element(find.byType(Scaffold)),
    ),
  );
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
  await t.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory(_folder)..createSync(recursive: true);
    await File(
      '${folder.path}/$file.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
  await t.pumpWidget(const SizedBox.shrink());
}

void main() {
  final nearFull = LunarCalendar.snapshotAt(DateTime.utc(2026, 12, 23, 1, 28));
  final newMoon = LunarCalendar.snapshotAt(DateTime.utc(2026, 12, 9, 0, 30));
  final quiet = LunarCalendar.snapshotAt(DateTime.utc(2026, 12, 13, 12));
  for (final concept in MoonConcept.values) {
    for (final (state, snapshot, width, scale) in [
      ('390', nearFull, 390.0, 1.0),
      ('320', nearFull, 320.0, 1.0),
      ('large-text', nearFull, 320.0, 2.0),
      ('amavasya', newMoon, 390.0, 1.0),
      ('no-reminder', quiet, 390.0, 1.0),
    ]) {
      testWidgets('${concept.title} $state', (t) async {
        await _render(
          t,
          Padding(
            padding: const EdgeInsets.all(16),
            child: MoonConceptPreview(concept: concept, snapshot: snapshot),
          ),
          '${concept.name}-$state',
          width: width,
          scale: scale,
        );
      });
    }
  }

  testWidgets('Three concepts comparison', (t) async {
    await _render(
      t,
      Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Moon Phase · design ideas',
              style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: 25,
                fontWeight: FontWeight.w800,
                color: AquaColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Three compact directions for BlueTrace',
              style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: 14,
                color: AquaColors.muted,
              ),
            ),
            const SizedBox(height: 32),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 24),
                  SizedBox(
                    width: 358,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${MoonConcept.values[i].letter}  ${MoonConcept.values[i].title}',
                          style: const TextStyle(
                            fontFamily: 'Manrope',
                            color: AquaColors.brand,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          MoonConcept.values[i].description,
                          style: const TextStyle(
                            fontFamily: 'Manrope',
                            color: AquaColors.muted,
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 24),
                        MoonConceptPreview(
                          concept: MoonConcept.values[i],
                          snapshot: nearFull,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 28),
            const Text(
              'Concept previews · example lunar dates · no app changes',
              style: TextStyle(
                fontFamily: 'Manrope',
                color: AquaColors.muted,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
      'comparison',
      width: 1178,
    );
  });
}
