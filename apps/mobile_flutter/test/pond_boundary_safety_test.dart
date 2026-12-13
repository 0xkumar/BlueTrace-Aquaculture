import 'dart:async';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_map_services.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/features/farmer/pond_boundary_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _Tiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

class _Search extends PondLocationSearch {
  @override
  Future<List<MapSearchResult>> search(String query) async => [
    const MapSearchResult('Village', LatLng(17, 82)),
  ];
}

void main() {
  final original = PondBoundary(const [
    LatLng(16, 81),
    LatLng(16, 81.001),
    LatLng(16.001, 81.001),
  ]);
  final confirm = find.byKey(const ValueKey('confirm-boundary'));
  Future<void> mount(
    WidgetTester t, {
    PondBoundary? initial,
    Future<LatLng> Function({bool requestPermission})? locator,
    ValueChanged<PondBoundary?>? onResult,
    double scale = 1,
    Size size = const Size(390, 844),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final search = _Search();
    addTearDown(search.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () async {
                final result = await Navigator.push<PondBoundary>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PondBoundaryScreen(
                      initialBoundary: initial,
                      locator:
                          locator ??
                          ({bool requestPermission = false}) async =>
                              throw const FormatException('GPS unavailable'),
                      locationSearch: search,
                      tileProvider: _Tiles(),
                    ),
                  ),
                );
                onResult?.call(result);
              },
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pump(const Duration(milliseconds: 400));
    if (locator == null || initial != null) await t.pumpAndSettle();
  }

  testWidgets(
    'search and GPS focus the camera without adding boundary corners',
    (t) async {
      await mount(
        t,
        locator: ({bool requestPermission = false}) async =>
            const LatLng(16.5, 81.5),
      );
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      expect(find.byKey(const ValueKey('boundary-point-0')), findsNothing);
      await t.enterText(find.byKey(const ValueKey('map-search')), 'Village');
      await t.tap(find.byTooltip('Search location'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, 'Village'));
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      expect(find.byKey(const ValueKey('boundary-point-0')), findsNothing);
    },
  );

  testWidgets('late GPS cannot move the camera after a farmer moves the map', (
    t,
  ) async {
    final gps = Completer<LatLng>();
    await mount(t, locator: ({bool requestPermission = false}) => gps.future);
    await t.tap(find.byTooltip('Zoom in'));
    await t.pump(const Duration(milliseconds: 350));
    final map = t.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
    final before = map.camera.center;
    gps.complete(const LatLng(10, 70));
    await t.pumpAndSettle();
    expect(map.camera.center, before);
    expect(find.byKey(const ValueKey('boundary-point-0')), findsNothing);
  });

  testWidgets('discarding edited corners returns no replacement boundary', (
    t,
  ) async {
    var returned = false;
    PondBoundary? result;
    await mount(
      t,
      initial: original,
      onResult: (value) {
        returned = true;
        result = value;
      },
    );
    await t.tap(find.byTooltip('Undo last point'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Discard boundary changes?'), findsOneWidget);
    await t.tap(find.text('Keep drawing'));
    await t.pumpAndSettle();
    expect(returned, isFalse);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await t.tap(find.text('Discard changes'));
    await t.pumpAndSettle();
    expect(returned, isTrue);
    expect(result, isNull);
    expect(original.points, hasLength(3));
  });

  testWidgets('double confirmation returns once without popping the parent', (
    t,
  ) async {
    var returned = 0;
    await mount(t, initial: original, onResult: (_) => returned++);
    await t.tap(confirm);
    await t.tap(confirm);
    await t.pumpAndSettle();
    expect(returned, 1);
    expect(find.text('Open'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final size in [
    const Size(320, 740),
    const Size(844, 390),
    const Size(800, 1100),
  ]) {
    testWidgets(
      'map controls fit ${size.width} x ${size.height} with large text',
      (t) async {
        await mount(t, initial: original, scale: 1.5, size: size);
        await t.ensureVisible(confirm);
        await t.pumpAndSettle();
        expect(t.widget<FilledButton>(confirm).onPressed, isNotNull);
        expect(t.takeException(), isNull);
      },
    );
  }
}
