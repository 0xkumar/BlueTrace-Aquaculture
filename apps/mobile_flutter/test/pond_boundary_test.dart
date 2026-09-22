import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aqualedger_mobile/core/domain/pond_boundary.dart';
import 'package:aqualedger_mobile/core/data/app_repository.dart';
import 'package:aqualedger_mobile/core/models/models.dart';

void main() {
  const square = [
    LatLng(16, 81),
    LatLng(16, 81.001),
    LatLng(16.001, 81.001),
    LatLng(16.001, 81),
  ];

  test(
    'geographic area matches a spherical rectangle, in both winding orders',
    () {
      final expected =
          6371008.8 *
          6371008.8 *
          (.001 * math.pi / 180) *
          (math.sin(16.001 * math.pi / 180) - math.sin(16 * math.pi / 180));
      final boundary = PondBoundary(square);
      expect(boundary.areaSquareMeters, closeTo(expected, .001));
      expect(
        PondBoundary(square.reversed).areaSquareMeters,
        closeTo(expected, .001),
      );
      expect(boundary.areaAcres * 4046.8564224, closeTo(expected, .001));
      expect(boundary.areaHectares * 10000, closeTo(expected, .001));
      expect(boundary.centroid.latitude, closeTo(16.0005, .0000001));
      expect(boundary.centroid.longitude, closeTo(81.0005, .0000001));
    },
  );

  test('area changes with latitude, not screen pixels', () {
    final equator = PondBoundary(const [
      LatLng(0, 0),
      LatLng(0, .001),
      LatLng(.001, .001),
      LatLng(.001, 0),
    ]);
    final north = PondBoundary(const [
      LatLng(60, 0),
      LatLng(60, .001),
      LatLng(60.001, .001),
      LatLng(60.001, 0),
    ]);
    expect(
      north.areaSquareMeters / equator.areaSquareMeters,
      closeTo(.5, .0001),
    );
  });

  test(
    'GeoJSON is closed, longitude first, and round trips without an extra point',
    () {
      final json = PondBoundary(square).toGeoJson();
      final ring = (json['coordinates'] as List).first as List;
      expect(ring.first, [81.0, 16.0]);
      expect(ring.last, ring.first);
      expect(ring.length, 5);
      expect(PondBoundary.fromGeoJson(json).points, square);
    },
  );

  test('three distinct corners and concave shapes are allowed', () {
    expect(PondBoundary(square.take(3)).areaSquareMeters, greaterThan(1));
    expect(
      PondBoundary(const [
        LatLng(16, 81),
        LatLng(16, 81.002),
        LatLng(16.001, 81.001),
        LatLng(16.002, 81.002),
        LatLng(16.002, 81),
      ]).areaSquareMeters,
      greaterThan(1),
    );
  });

  test(
    'invalid, duplicate, crossing, collinear and huge boundaries are rejected',
    () {
      for (final points in <List<LatLng>>[
        square.take(2).toList(),
        [...square, square.first],
        [square[0], square[2], square[1], square[3]],
        const [LatLng(16, 81), LatLng(16, 81.001), LatLng(16, 81.002)],
        const [LatLng(0, 0), LatLng(0, 5), LatLng(5, 5)],
        const [LatLng(double.nan, 81), LatLng(16, 81.001), LatLng(16.001, 81)],
        const [
          LatLng(16, double.infinity),
          LatLng(16, 81.001),
          LatLng(16.001, 81),
        ],
        const [LatLng(16, 181), LatLng(16, 81.001), LatLng(16.001, 81)],
        const [LatLng(91, 81), LatLng(16, 81.001), LatLng(16.001, 81)],
        List.generate(501, (i) => LatLng(16 + i / 1000000, 81)),
      ]) {
        expect(() => PondBoundary(points), throwsFormatException);
      }
    },
  );

  test('GeoJSON holes, open rings and extra dimensions are rejected', () {
    final json = PondBoundary(square).toGeoJson();
    final ring = (json['coordinates'] as List).first;
    for (final coordinates in [
      [ring, ring],
      [
        [81, 16],
        [81.001, 16],
        [81.001, 16.001],
      ],
      [
        [
          [81, 16, 0],
          [81.001, 16],
          [81.001, 16.001],
          [81, 16, 0],
        ],
      ],
    ]) {
      expect(
        () => PondBoundary.fromGeoJson({
          'type': 'Polygon',
          'coordinates': coordinates,
        }),
        throwsFormatException,
      );
    }
  });

  test(
    'demo save persists polygon and area across repository instances',
    () async {
      SharedPreferences.setMockInitialValues({});
      final boundary = PondBoundary(square);
      await DemoAppRepository().createPond(
        name: 'North pond',
        species: Species.vannamei,
        stockingDate: DateTime.now(),
        purchasedPl: 100000,
        bonusPl: 5000,
        boundary: boundary,
      );
      final rows = await DemoAppRepository().farmerPonds();
      expect(rows, hasLength(1));
      expect(rows.single.name, 'North pond');
      expect(rows.single.boundary!.toGeoJson(), boundary.toGeoJson());
      expect(
        rows.single.areaSquareMeters,
        closeTo(boundary.areaSquareMeters, .001),
      );
      expect(rows.single.locationUpdatedAt, isNotNull);
    },
  );
}
