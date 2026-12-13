// Design preview only. No production chooser widget is changed by this file.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/features/farmer/compact_record_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _farms = [
  (
    name: 'Blue Farm',
    ponds: [
      (name: 'Test 1', area: '2.4 acres', status: 'Ready for first cycle'),
      (name: 'Test 2', area: '1.8 acres', status: 'Previous cycle closed'),
    ],
  ),
  (
    name: 'Coastal Farm',
    ponds: [
      (name: 'Pond 1', area: '3.0 acres', status: 'Ready for first cycle'),
      (name: 'Pond 2', area: '2.1 acres', status: 'Previous cycle closed'),
    ],
  ),
];

const _small = TextStyle(
  fontFamily: 'Noto Sans',
  fontSize: 12,
  height: 1.4,
  fontWeight: FontWeight.w400,
  color: AquaColors.muted,
);

class _PondSelectionConcept extends StatelessWidget {
  const _PondSelectionConcept({required this.outlined});
  final bool outlined;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        onPressed: () {},
        icon: const Icon(Icons.arrow_back, size: 23),
      ),
      titleSpacing: 4,
      title: const Text('Start Cycle'),
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        const Text(
          'Choose a pond',
          style: TextStyle(
            fontSize: 16,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: AquaColors.ink,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Select a pond to enter its stocking details.',
          style: CompactRecordControls.value.copyWith(color: AquaColors.muted),
        ),
        const SizedBox(height: 26),
        for (final farm in _farms) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: AquaColors.brand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    farm.name,
                    style: CompactRecordControls.label.copyWith(
                      color: AquaColors.brandStrong,
                    ),
                  ),
                ),
                const Text('2 ponds', style: _small),
              ],
            ),
          ),
          if (outlined)
            for (final pond in farm.ponds) ...[
              _PondRow(pond: pond, outlined: true),
              const SizedBox(height: 8),
            ]
          else
            DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border.symmetric(
                  horizontal: BorderSide(color: AquaColors.line),
                ),
              ),
              child: Column(
                children: [
                  for (var index = 0; index < farm.ponds.length; index++) ...[
                    if (index > 0)
                      const Divider(height: 1, thickness: 1, indent: 12),
                    _PondRow(pond: farm.ponds[index], outlined: false),
                  ],
                ],
              ),
            ),
          SizedBox(height: outlined ? 20 : 28),
        ],
        const SizedBox(height: 2),
        const Text(
          'Only ponds without an active cycle appear here.',
          style: _small,
        ),
      ],
    ),
  );
}

class _PondRow extends StatelessWidget {
  const _PondRow({required this.pond, required this.outlined});
  final ({String name, String area, String status}) pond;
  final bool outlined;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: outlined
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: AquaColors.line),
          )
        : null,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () {},
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          pond.name,
                          style: CompactRecordControls.label,
                        ),
                      ),
                      Text(pond.area, style: _small),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(pond.status, style: _small),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const Icon(Icons.chevron_right, size: 20, color: AquaColors.brand),
          ],
        ),
      ),
    ),
  );
}

Future<void> _loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final fonts = FontLoader('Noto Sans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/usr/share/fonts/truetype/noto/NotoSans-$weight.ttf',
            ).readAsBytes(),
          ),
        ),
      );
    }
    await fonts.load();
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
  for (final outlined in [false, true]) {
    final name = outlined ? 'b-compact-cards' : 'a-flat-list';
    testWidgets(
      'capture Start Cycle pond selection design $name',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await _loadFonts(tester);
        final capture = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: capture,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AquaTheme.light,
              home: _PondSelectionConcept(outlined: outlined),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final image =
              await (capture.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(
            '../../preview/start-cycle-pond-selection-design',
          )..createSync(recursive: true);
          await File(
            '${dir.path}/$name.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      },
      skip:
          Platform.environment['BLUETRACE_CAPTURE_START_CYCLE_CHOOSER'] != '1',
    );
  }
}
