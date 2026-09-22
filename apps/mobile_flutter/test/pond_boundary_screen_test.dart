import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/features/farmer/pond_boundary_screen.dart';

class _NoNetworkTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

Future<LatLng> _denied({bool requestPermission = false}) async =>
    throw const FormatException(
      'Location denied. Search or move the map manually.',
    );

void main() {
  testWidgets(
    'denied GPS does not block drawing, undo, clear or confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      PondBoundary? confirmed;
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  confirmed = await Navigator.push<PondBoundary>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PondBoundaryScreen(
                        locator: _denied,
                        tileProvider: _NoNetworkTiles(),
                      ),
                    ),
                  );
                },
                child: const Text('Open map'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open map'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final confirm = find.byKey(const ValueKey('confirm-boundary'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.byTooltip('Current location'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Location denied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draw boundary'));
      await tester.pump();
      final topLeft = tester.getTopLeft(find.byType(FlutterMap));
      // Tap inside the map, away from the map control overlays.
      for (final offset in const [
        Offset(90, 115),
        Offset(245, 115),
        Offset(240, 245),
      ]) {
        await tester.tapAt(topLeft + offset);
        await tester.pump(const Duration(milliseconds: 350));
      }
      expect(find.byKey(const ValueKey('boundary-point-2')), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.tap(find.byTooltip('Undo last point'));
      await tester.pump();
      expect(find.byKey(const ValueKey('boundary-point-2')), findsNothing);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tapAt(topLeft + const Offset(240, 245));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear boundary'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('boundary-point-0')), findsNothing);
      for (final offset in const [
        Offset(90, 115),
        Offset(245, 115),
        Offset(240, 245),
      ]) {
        await tester.tapAt(topLeft + offset);
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.drag(
        find.byKey(const ValueKey('boundary-point-2')),
        const Offset(-20, 10),
      );
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(confirmed, isNotNull);
      expect(confirmed!.points, hasLength(3));
      expect(confirmed!.areaSquareMeters, greaterThan(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'existing boundary reopens with its points and fits a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final boundary = PondBoundary(const [
        LatLng(16, 81),
        LatLng(16, 81.001),
        LatLng(16.001, 81.001),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: AquaTheme.light,
          home: PondBoundaryScreen(
            initialBoundary: boundary,
            tileProvider: _NoNetworkTiles(),
            locator: _denied,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('boundary-point-2')), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('confirm-boundary')),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(360, 640);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
