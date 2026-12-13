import 'dart:async';
import 'package:aqualedger_mobile/app/theme.dart';
import 'package:aqualedger_mobile/core/data/pond_map_services.dart';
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
  final queries = <String>[];
  final places = <String, Completer<List<MapPlaceSuggestion>>>{};
  final resolutions = <String>[];
  final resolved = <String, Completer<MapSearchResult>>{};
  int manualSearches = 0;
  @override
  Future<List<MapPlaceSuggestion>> suggest(String query, {LatLng? near}) {
    queries.add(query);
    return (places[query] ??= Completer<List<MapPlaceSuggestion>>()).future;
  }

  @override
  Future<MapSearchResult> resolve(MapPlaceSuggestion suggestion) {
    resolutions.add(suggestion.label);
    return (resolved[suggestion.label] ??= Completer<MapSearchResult>()).future;
  }

  @override
  Future<List<MapSearchResult>> search(String query) async {
    manualSearches++;
    return [const MapSearchResult('Manual Village', LatLng(16.6, 81.6))];
  }
}

void main() {
  final field = find.byKey(const ValueKey('map-search'));
  const village = MapPlaceSuggestion(
    'Bhimavaram, Andhra Pradesh',
    magicKey: 'village',
  );
  Future<_Search> mount(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool keyboard = false,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    if (keyboard) {
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(t.view.resetViewInsets);
    }
    final search = _Search();
    addTearDown(search.dispose);
    addTearDown(() async {
      await t.pumpWidget(const SizedBox());
      await t.pump();
    });
    await t.pumpWidget(
      MaterialApp(
        theme: AquaTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: PondBoundaryScreen(
          locationSearch: search,
          tileProvider: _Tiles(),
          locator: ({bool requestPermission = false}) async =>
              throw const FormatException('GPS unavailable'),
        ),
      ),
    );
    await t.pumpAndSettle();
    return search;
  }

  Future<void> type(WidgetTester t, String query) async {
    await t.enterText(field, query);
    await t.pump(const Duration(milliseconds: 350));
  }

  testWidgets(
    'suggestions start after three characters and debounce fast typing without dismissing the keyboard',
    (t) async {
      final search = await mount(t);
      await t.enterText(field, 'Bh');
      await t.pump(const Duration(milliseconds: 500));
      expect(search.queries, isEmpty);
      await t.enterText(field, 'Bhi');
      await t.pump(const Duration(milliseconds: 200));
      await t.enterText(field, 'Bhim');
      await t.pump(const Duration(milliseconds: 349));
      expect(search.queries, isEmpty);
      await t.pump(const Duration(milliseconds: 1));
      expect(search.queries, ['Bhim']);
      search.places['Bhim']!.complete([village]);
      await t.pumpAndSettle();
      expect(find.widgetWithText(ListTile, village.label), findsOneWidget);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue,
      );
      expect(search.resolutions, isEmpty);
    },
  );

  testWidgets('out of order suggestions and errors cannot replace newer text', (
    t,
  ) async {
    final search = await mount(t);
    await type(t, 'Bhi');
    await type(t, 'Bhim');
    search.places['Bhim']!.complete([village]);
    await t.pumpAndSettle();
    search.places['Bhi']!.completeError(const FormatException('Old error'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ListTile, village.label), findsOneWidget);
    expect(find.text('Old error'), findsNothing);
    await type(t, 'Bhimava');
    await type(t, 'Bhimavaram');
    search.places['Bhimavaram']!.complete([village]);
    await t.pumpAndSettle();
    search.places['Bhimava']!.complete([
      const MapPlaceSuggestion('Old village', magicKey: 'old'),
    ]);
    await t.pumpAndSettle();
    expect(find.text('Old village'), findsNothing);
    expect(find.widgetWithText(ListTile, village.label), findsOneWidget);
  });

  testWidgets(
    'clearing or shortening a query immediately removes suggestions and invalidates pending requests',
    (t) async {
      final search = await mount(t);
      await type(t, 'Bhim');
      search.places['Bhim']!.complete([village]);
      await t.pumpAndSettle();
      await t.enterText(field, 'Bh');
      await t.pump();
      expect(find.byKey(const ValueKey('map-place-suggestions')), findsNothing);
      await type(t, 'Bhimava');
      await t.enterText(field, '');
      await t.pump();
      search.places['Bhimava']!.complete([village]);
      await t.pumpAndSettle();
      expect(find.widgetWithText(ListTile, village.label), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'selecting a suggestion resolves and focuses its exact place without adding corners',
    (t) async {
      final search = await mount(t);
      await type(t, 'Bhim');
      search.places['Bhim']!.complete([village]);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, village.label));
      await t.pump();
      expect(search.resolutions, [village.label]);
      search.resolved[village.label]!.complete(
        const MapSearchResult('Bhimavaram town', LatLng(16.75, 81.9)),
      );
      await t.pumpAndSettle();
      final map = t.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      expect(map.camera.center, const LatLng(16.75, 81.9));
      expect(t.widget<TextField>(field).controller!.text, 'Bhimavaram town');
      expect(find.byKey(const ValueKey('map-place-suggestions')), findsNothing);
      expect(find.byKey(const ValueKey('boundary-point-0')), findsNothing);
      expect(
        t
            .widget<FilledButton>(
              find.byKey(const ValueKey('confirm-boundary')),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'a failed place resolution can be retried without moving the map',
    (t) async {
      final search = await mount(t);
      final map = t.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      final before = map.camera.center;
      await type(t, 'Bhim');
      search.places['Bhim']!.complete([village]);
      await t.pumpAndSettle();
      final choice = find.widgetWithText(ListTile, village.label);
      await t.tap(choice);
      await t.pump();
      search.resolved[village.label]!.completeError(
        const FormatException('Place unavailable'),
      );
      await t.pumpAndSettle();
      expect(map.camera.center, before);
      expect(find.text('Place unavailable'), findsOneWidget);
      expect(t.widget<ListTile>(choice).onTap, isNotNull);
      search.resolved.remove(village.label);
      await t.tap(choice);
      await t.pump();
      search.resolved[village.label]!.complete(
        const MapSearchResult('Bhimavaram town', LatLng(16.75, 81.9)),
      );
      await t.pumpAndSettle();
      expect(map.camera.center, const LatLng(16.75, 81.9));
      expect(find.text('Place unavailable'), findsNothing);
      expect(find.byKey(const ValueKey('boundary-point-0')), findsNothing);
    },
  );

  testWidgets(
    'typing another query while resolving a place prevents a late map jump',
    (t) async {
      final search = await mount(t);
      final map = t.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      final before = map.camera.center;
      await type(t, 'Bhim');
      search.places['Bhim']!.complete([village]);
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, village.label));
      await t.pump();
      await t.enterText(field, 'Narsapur');
      search.resolved[village.label]!.complete(
        const MapSearchResult('Old town', LatLng(17, 82)),
      );
      await t.pump();
      expect(map.camera.center, before);
      await t.pump(const Duration(milliseconds: 350));
      search.places['Narsapur']!.complete([]);
      await t.pumpAndSettle();
      expect(find.textContaining('No matching places'), findsOneWidget);
    },
  );

  testWidgets(
    'network failures show a fallback and manual Search cancels a pending debounce',
    (t) async {
      final search = await mount(t);
      await type(t, 'Bhim');
      search.places['Bhim']!.completeError(
        const FormatException('Suggestions unavailable'),
      );
      await t.pumpAndSettle();
      expect(find.text('Suggestions unavailable'), findsOneWidget);
      await t.enterText(field, 'Narsapur');
      await t.tap(find.byTooltip('Search location'));
      await t.pumpAndSettle();
      expect(search.queries, ['Bhim']);
      expect(search.manualSearches, 1);
      expect(find.widgetWithText(ListTile, 'Manual Village'), findsOneWidget);
      expect(find.text('Suggestions unavailable'), findsNothing);
    },
  );

  testWidgets(
    'leaving cancels debounce and ignores an in flight suggestion response',
    (t) async {
      final search = await mount(t);
      await t.enterText(field, 'Bhim');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      expect(search.queries, isEmpty);
      final next = await mount(t);
      await type(t, 'Bhim');
      await t.pumpWidget(const SizedBox());
      next.places['Bhim']!.complete([village]);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  for (final size in [const Size(320, 740), const Size(844, 390)]) {
    testWidgets(
      'suggestions fit ${size.width} wide with large text and keyboard',
      (t) async {
        final search = await mount(t, size: size, scale: 1.5, keyboard: true);
        await type(t, 'Bhim');
        search.places['Bhim']!.complete([
          village,
          const MapPlaceSuggestion(
            'Bhimavaram Rural, West Godavari, Andhra Pradesh',
            magicKey: 'rural',
          ),
        ]);
        await t.pumpAndSettle();
        expect(find.widgetWithText(ListTile, village.label), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
