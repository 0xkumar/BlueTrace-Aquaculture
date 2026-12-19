import 'dart:io';
import 'dart:ui' as ui;

import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/data/pond_edit_repository.dart';
import 'package:aqualedger_mobile/core/data/quick_input_repository.dart';
import 'package:aqualedger_mobile/core/data/seed_repository.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/widgets/session_draft.dart';
import 'package:aqualedger_mobile/features/farmer/add_pond_screen.dart';
import 'package:aqualedger_mobile/features/farmer/pond_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pond_preparation_ui_test.dart' show fonts;

const locationKey = ValueKey('pond-location-text');
final outline = PondBoundary(const [
  LatLng(16, 81),
  LatLng(16, 81.001),
  LatLng(16.001, 81.001),
]);

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (Platform.environment['BLUETRACE_CAPTURE_CREATE_LOCATION'] != '1') {
    return;
  }
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(
      '../../preview/create-pond-optional-location-20261215',
    );
    await dir.create(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> host(
    WidgetTester tester, {
    double width = 390,
  }) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        appRepositoryProvider.overrideWithValue(DemoAppRepository()),
        quickInputRepositoryProvider.overrideWithValue(
          QuickInputRepository(demo: true),
        ),
        pondEditRepositoryProvider.overrideWithValue(
          PondEditRepository(demo: true),
        ),
        seedFarmsProvider.overrideWith(
          (ref) async => const [FarmChoice('farm', 'Lakshmi Aqua Farm')],
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> show(
    WidgetTester tester,
    ProviderContainer container,
    Widget page, {
    GlobalKey? boundary,
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AquaTheme.light,
          builder: (context, child) => SessionDraftScope(
            store: container.read(sessionDraftStoreProvider),
            child: RepaintBoundary(
              key: boundary,
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
            ),
          ),
          home: page,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, Key key, String text) async {
    final field = find.byKey(key);
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
  }

  Future<void> fillRequired(WidgetTester tester) async {
    await enter(tester, const ValueKey('pond-name'), 'North Pond');
    await enter(tester, const ValueKey('pond-area'), '1.25');
    await enter(tester, const ValueKey('pond-depth'), '5');
    tester.testTextInput.hide();
    final draw = find.byKey(const ValueKey('draw-pond'));
    await tester.ensureVisible(draw);
    await tester.tap(draw);
    // Map interactions have their own tests; return the confirmed outline.
    Navigator.of(tester.element(find.byType(AddPondScreen))).pop(outline);
    await tester.pumpAndSettle();
  }

  for (final (name, width, scale) in [
    ('phone', 390.0, 1.0),
    ('narrow-large', 320.0, 1.6),
  ]) {
    testWidgets('optional location saves and reopens in Edit Pond at $name', (
      tester,
    ) async {
      await fonts(tester);
      final container = await host(tester, width: width);
      final boundary = GlobalKey();
      await show(
        tester,
        container,
        const AddPondScreen(),
        boundary: boundary,
        scale: scale,
      );
      await fillRequired(tester);
      expect(find.text('Location (optional)'), findsOneWidget);
      await enter(tester, locationKey, '  Beside the inlet, Kolleru  ');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await capture(tester, boundary, 'create-$name');
      await tester.tap(find.byKey(const ValueKey('create-pond')));
      await tester.pumpAndSettle();
      expect(find.text('Pond Created Successfully'), findsOneWidget);
      final saved =
          (await container.read(quickInputRepositoryProvider).ponds()).single;
      expect(saved.data['location_text'], 'Beside the inlet, Kolleru');
      expect(
        PondBoundary.locationFromRow(saved.data)!.sameOutline(outline),
        isTrue,
      );
      expect(saved.data['area'], 1.25);
      expect(saved.data['depth'], 5);
      // Reopen the saved record with the real editor repository.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await show(tester, container, EditPondScreen(pondId: saved.id));
      final field = find.byKey(const ValueKey('edit-pond-location'));
      await tester.ensureVisible(field);
      expect(
        tester.widget<TextField>(field).controller!.text,
        'Beside the inlet, Kolleru',
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final text in ['', '   ']) {
    testWidgets(
      'Create Pond accepts ${text.isEmpty ? 'empty' : 'whitespace'} location',
      (tester) async {
        final container = await host(tester);
        await show(tester, container, const AddPondScreen());
        await fillRequired(tester);
        await enter(tester, locationKey, text);
        tester.testTextInput.hide();
        await tester.tap(find.byKey(const ValueKey('create-pond')));
        await tester.pumpAndSettle();
        expect(find.text('Pond Created Successfully'), findsOneWidget);
        final pond =
            (await container.read(quickInputRepositoryProvider).ponds()).single;
        expect(pond.data['location_text'], isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('optional location keeps its unfinished draft and limits input', (
    tester,
  ) async {
    final container = await host(tester);
    await show(tester, container, const AddPondScreen());
    await enter(tester, locationKey, List.filled(161, 'a').join());
    expect(
      tester.widget<TextField>(find.byKey(locationKey)).controller!.text.length,
      160,
    );
    await enter(tester, locationKey, 'Beside the inlet');
    tester.testTextInput.hide();
    await show(tester, container, const Scaffold(body: Text('Another page')));
    await show(tester, container, const AddPondScreen());
    await tester.ensureVisible(find.byKey(locationKey));
    expect(
      tester.widget<TextField>(find.byKey(locationKey)).controller!.text,
      'Beside the inlet',
    );
    expect(tester.takeException(), isNull);
  });
}
