import 'dart:io';
import 'dart:ui' as ui;
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/features/farmer/add_pond_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../test/pond_preparation_ui_test.dart' show fonts;

void main() {
  testWidgets('capture actual required boundary form', (t) async {
    // This file runs only through Flutter's test runner for release captures.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await fonts(t);
    final key = GlobalKey();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          seedFarmsProvider.overrideWith(
            (ref) async => const [FarmChoice('farm', 'Blue Farm')],
          ),
          quickInputRepositoryProvider.overrideWithValue(
            QuickInputRepository(demo: true),
          ),
        ],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: AquaTheme.light,
            home: const AddPondScreen(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> capture(String name) async {
      await t.runAsync(() async {
        final img =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory(
          '../../preview/pond-boundary-implemented-20261206',
        );
        await dir.create(recursive: true);
        await File(
          '${dir.path}/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        img.dispose();
      });
    }

    await capture('create-pond');
    await t.enterText(find.byKey(const ValueKey('pond-name')), 'Pond 1');
    await t.enterText(find.byKey(const ValueKey('pond-area')), '2.50');
    await t.enterText(find.byKey(const ValueKey('pond-depth')), '5');
    t.testTextInput.hide();
    await t.tap(find.byKey(const ValueKey('draw-pond')));
    Navigator.of(t.element(find.byType(AddPondScreen))).pop(
      PondBoundary(const [
        LatLng(16, 81),
        LatLng(16, 81.001),
        LatLng(16.001, 81.001),
      ]),
    );
    await t.pumpAndSettle();
    await capture('create-pond-confirmed');
    t.view.physicalSize = const Size(320, 740);
    await t.pumpAndSettle();
    await capture('create-pond-small');
    expect(t.takeException(), isNull);
  });
}
