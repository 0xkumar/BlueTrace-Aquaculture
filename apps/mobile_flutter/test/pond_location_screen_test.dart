import 'dart:async';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_map_services.dart';
import 'package:aqualedger_mobile/core/domain/pond_location.dart';
import 'package:aqualedger_mobile/features/farmer/pond_location_screen.dart';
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
    const MapSearchResult('Village', LatLng(16.5, 81.5)),
  ];
}

void main() {
  final confirm = find.byKey(const ValueKey('confirm-pond-location'));
  Future<void> mount(
    WidgetTester tester, {
    PondLocation? initial,
    Future<LatLng> Function({bool requestPermission})? locator,
    ValueChanged<PondLocation?>? result,
    double width = 390,
    double height = 844,
    double scale = 1,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final search = _Search();
    addTearDown(search.dispose);
    await tester.pumpWidget(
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
              onPressed: () async {
                final chosen = await Navigator.push<PondLocation>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PondLocationScreen(
                      pondName: 'Pond 1',
                      initialLocation: initial,
                      tileProvider: _Tiles(),
                      locationSearch: search,
                      locator: locator,
                    ),
                  ),
                );
                result?.call(chosen);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester) async {
    await tester.tapAt(
      tester.getCenter(find.byType(FlutterMap)) - const Offset(50, 0),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a map tap is required; confirmation returns just the selected pin',
    (t) async {
      PondLocation? saved;
      await mount(t, result: (value) => saved = value);
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      expect(find.text('Draw boundary'), findsNothing);
      await pick(t);
      expect(find.byKey(const ValueKey('pond-location-pin')), findsOneWidget);
      await t.tap(confirm);
      await t.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved!.latitude, inInclusiveRange(-90, 90));
      expect(find.text('Open'), findsOneWidget);
    },
  );

  testWidgets(
    'saved location reopens unchanged and changed location can be discarded',
    (t) async {
      final original = PondLocation(16.512, 81.471);
      PondLocation? saved;
      await mount(t, initial: original, result: (value) => saved = value);
      expect(find.text(original.label), findsOneWidget);
      await pick(t);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Discard this location change?'), findsOneWidget);
      await t.tap(find.text('Keep editing'));
      await t.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(saved, isNull);
      expect(find.text('Open'), findsOneWidget);
    },
  );

  testWidgets('denied GPS does not block manually selecting the pond', (
    t,
  ) async {
    await mount(
      t,
      locator: ({bool requestPermission = false}) async =>
          throw const FormatException('Location access is optional.'),
    );
    await t.tap(find.byTooltip('Current location'));
    await t.pumpAndSettle();
    expect(find.text('Location access is optional.'), findsOneWidget);
    expect(t.widget<FilledButton>(confirm).onPressed, isNull);
    await pick(t);
    expect(t.widget<FilledButton>(confirm).onPressed, isNotNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('search and GPS move the camera without inventing a pond pin', (
    t,
  ) async {
    await mount(
      t,
      locator: ({bool requestPermission = false}) async =>
          const LatLng(16.6, 81.6),
    );
    await t.enterText(
      find.byKey(const ValueKey('pond-location-search')),
      'Village',
    );
    await t.tap(find.byTooltip('Search location'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ListTile, 'Village'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(confirm).onPressed, isNull);
    await t.tap(find.byTooltip('Current location'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(confirm).onPressed, isNull);
    expect(find.byKey(const ValueKey('pond-location-pin')), findsNothing);
  });

  testWidgets(
    'late GPS completion does not move a map the farmer has already used',
    (t) async {
      final pending = Completer<LatLng>();
      await mount(
        t,
        locator: ({bool requestPermission = false}) => pending.future,
      );
      await t.tap(find.byTooltip('Current location'));
      await t.pump();
      await pick(t);
      final before = MapController.of(
        t.element(find.byType(TileLayer)),
      ).camera.center;
      pending.complete(const LatLng(20, 85));
      await t.pumpAndSettle();
      expect(
        MapController.of(t.element(find.byType(TileLayer))).camera.center,
        before,
      );
      expect(find.byKey(const ValueKey('pond-location-pin')), findsOneWidget);
    },
  );

  testWidgets(
    'double confirmation returns one result and leaves the parent page open',
    (t) async {
      var returns = 0;
      await mount(
        t,
        initial: PondLocation(16.5, 81.5),
        result: (_) => returns++,
      );
      final save = t.widget<FilledButton>(confirm).onPressed!;
      save();
      save();
      await t.pumpAndSettle();
      expect(returns, 1);
      expect(find.text('Open'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  for (final size in [
    (320.0, 640.0, 1.5),
    (844.0, 390.0, 1.0),
    (768.0, 1024.0, 1.0),
  ]) {
    testWidgets(
      'pin controls fit ${size.$1}x${size.$2} at text scale ${size.$3}',
      (t) async {
        await mount(
          t,
          initial: PondLocation(16.5, 81.5),
          width: size.$1,
          height: size.$2,
          scale: size.$3,
        );
        await t.ensureVisible(confirm);
        await t.pumpAndSettle();
        expect(confirm.hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
