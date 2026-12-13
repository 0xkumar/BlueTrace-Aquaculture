import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/nursery_shifting_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/features/farmer/nursery_shifting_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_input_screen.dart';
import 'package:aqualedger_mobile/features/farmer/quick_record_forms.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'record_form_test_support.dart';

Future<void> _fonts() async {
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
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  expect(tester.takeException(), isNull);
  await tester.runAsync(() async {
    final render =
        boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory('../../preview/pond-refinements-implemented')
      ..createSync(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _mount(
  WidgetTester tester,
  GlobalKey boundary,
  Widget page, {
  double width = 390,
  double scale = 1,
  List<QuickPond> ponds = const [],
}) async {
  tester.view.physicalSize = Size(width, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
        quickPondsProvider.overrideWith((ref) async => ponds),
        nurseryTransfersProvider('source').overrideWith((ref) async => []),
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
          home: page,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final enabled =
      Platform.environment['BLUETRACE_CAPTURE_POND_REFINEMENTS'] == '1';
  testWidgets(
    'capture nursery availability and full/partial harvest guidance',
    (tester) async {
      await tester.runAsync(_fonts);
      SharedPreferences.setMockInitialValues({});
      for (final (width, scale) in [(390.0, 1.0), (320.0, 1.4)]) {
        QuickPond pond(String id, String name, {bool running = false}) =>
            QuickPond({
              'id': id,
              'name': name,
              'farm_id': 'farm',
              'farm_name': 'Coastal Farm',
              'species': 'VANNAMEI',
              'status': 'ACTIVE',
              'stocking_date': running ? '2026-11-01' : null,
              'purchased_pl': running ? 100000 : 0,
              'bonus_pl': 0,
              'check_tray_count': 2,
              'area_square_meters': 4046.86,
            });
        final boundary = GlobalKey();
        await _mount(
          tester,
          boundary,
          const NurseryShiftingScreen(pondId: 'source'),
          width: width,
          scale: scale,
          ponds: [
            pond('source', 'Nursery 1', running: true),
            pond('running-one', 'East Pond', running: true),
            pond('ready-one', 'North Pond'),
            pond('running-two', 'South Pond', running: true),
            pond('ready-two', 'West Pond'),
          ],
        );
        await tester.tap(find.byKey(const ValueKey('shift-existing-pond')));
        await tester.pumpAndSettle();
        await _capture(tester, boundary, 'nursery-menu-${width.toInt()}');
        await tester.pumpWidget(const SizedBox.shrink());
      }
      for (final full in [false, true]) {
        seedRecordPond();
        final boundary = GlobalKey();
        await _mount(
          tester,
          boundary,
          Scaffold(
            body: QuickRecordForm(
              pond: testRecordPond(),
              kind: QuickInputKind.harvest,
            ),
          ),
        );
        if (full) {
          await tester.tap(find.text('Full harvest'));
          await tester.pumpAndSettle();
        }
        await _capture(
          tester,
          boundary,
          full ? 'full-harvest' : 'partial-harvest',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    skip: !enabled,
  );
}
