import 'dart:math' as math;
import 'package:latlong2/latlong.dart';

/// WGS84 boundary vertices, without the duplicate closing vertex in memory.
/// GeoJSON always serializes a closed ring in [longitude, latitude] order.
class PondBoundary {
  PondBoundary(Iterable<LatLng> vertices)
    : points = List<LatLng>.unmodifiable(vertices) {
    final message = validationError(points);
    if (message != null) throw FormatException(message);
  }

  final List<LatLng> points;

  /// Location outlines are independent of the farmer's entered pond size.
  static PondBoundary? locationFromRow(Map<String, dynamic> row) {
    final json = row['map_boundary_geojson'] ?? row['boundary_geojson'];
    return json == null
        ? null
        : PondBoundary.fromGeoJson(Map<String, dynamic>.from(json as Map));
  }

  bool sameOutline(PondBoundary? other) {
    if (other == null || points.length != other.points.length) return false;
    bool near(LatLng a, LatLng b) =>
        (a.latitude - b.latitude).abs() < 1e-10 &&
        (a.longitude - b.longitude).abs() < 1e-10;
    for (var start = 0; start < points.length; start++) {
      for (final direction in [1, -1]) {
        if (List.generate(points.length, (i) => i).every(
          (i) => near(
            points[i],
            other.points[(start + direction * i) % points.length],
          ),
        )) {
          return true;
        }
      }
    }
    return false;
  }

  static const squareMetersPerAcre = 4046.8564224;
  static const maxPoints = 500;
  static const maxAreaSquareMeters = 100000000.0;
  static const _earthRadius = 6371008.8;

  factory PondBoundary.fromGeoJson(Map<String, dynamic> json) {
    final coordinates = json['coordinates'];
    if (json['type'] != 'Polygon' ||
        coordinates is! List ||
        coordinates.length != 1 ||
        coordinates.first is! List) {
      throw const FormatException('A pond must have one polygon boundary.');
    }
    final ring = coordinates.first as List;
    if (ring.length < 4 || ring.length > maxPoints + 1) {
      throw const FormatException('A closed boundary needs 3–500 points.');
    }
    final vertices = ring.map((pair) {
      if (pair is! List ||
          pair.length != 2 ||
          pair[0] is! num ||
          pair[1] is! num) {
        throw const FormatException('Invalid boundary coordinate.');
      }
      return LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble());
    }).toList();
    if (!_samePoint(vertices.first, vertices.last)) {
      throw const FormatException('The polygon ring must be closed.');
    }
    vertices.removeLast();
    return PondBoundary(vertices);
  }

  Map<String, dynamic> toGeoJson() => {
    'type': 'Polygon',
    'coordinates': [
      [...points, points.first].map((p) => [p.longitude, p.latitude]).toList(),
    ],
  };

  /// Spherical geographic area preview (not a projected/pixel area).
  /// The database recomputes the authoritative WGS84 spheroidal area.
  double get areaSquareMeters => geographicArea(points);
  double get areaAcres => areaSquareMeters / squareMetersPerAcre;
  double get areaHectares => areaSquareMeters / 10000;

  /// Local polygon centroid for preview; the server computes its own centroid.
  LatLng get centroid {
    final origin = points.first;
    double signedArea = 0, x = 0, y = 0;
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      final ax = a.longitude - origin.longitude;
      final ay = a.latitude - origin.latitude;
      final bx = b.longitude - origin.longitude;
      final by = b.latitude - origin.latitude;
      final cross = ax * by - bx * ay;
      signedArea += cross;
      x += (ax + bx) * cross;
      y += (ay + by) * cross;
    }
    return LatLng(
      origin.latitude + y / (3 * signedArea),
      origin.longitude + x / (3 * signedArea),
    );
  }

  static double geographicArea(List<LatLng> points) {
    if (points.length < 3) return 0;
    double sum = 0;
    // Subtracting the first latitude's sine reduces cancellation for small ponds.
    final baseSin = math.sin(points.first.latitude * math.pi / 180);
    for (var i = 0; i < points.length; i++) {
      final previous = points[(i + points.length - 1) % points.length];
      final next = points[(i + 1) % points.length];
      sum +=
          (next.longitude - previous.longitude) *
          math.pi /
          180 *
          (math.sin(points[i].latitude * math.pi / 180) - baseSin);
    }
    return (sum * _earthRadius * _earthRadius / 2).abs();
  }

  static String? validationError(List<LatLng> points) {
    if (points.length < 3) return 'Tap at least 3 corners around your pond.';
    if (points.length > maxPoints) {
      return 'Use no more than 500 boundary points.';
    }
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (!p.latitude.isFinite ||
          !p.longitude.isFinite ||
          p.latitude.abs() > 90 ||
          p.longitude.abs() > 180) {
        return 'A boundary point is outside the valid map coordinates.';
      }
      for (var j = 0; j < i; j++) {
        if (_samePoint(p, points[j])) {
          return 'Two corners overlap. Undo or move a point.';
        }
      }
    }
    final longitudes = points.map((p) => p.longitude);
    if (longitudes.reduce(math.max) - longitudes.reduce(math.min) > 180) {
      return 'The boundary must fit within one local map area.';
    }
    for (var i = 0; i < points.length; i++) {
      for (var j = i + 1; j < points.length; j++) {
        if (j == i + 1 || (i == 0 && j == points.length - 1)) continue;
        if (_intersects(
          points[i],
          points[(i + 1) % points.length],
          points[j],
          points[(j + 1) % points.length],
        )) {
          return 'Boundary lines cross. Undo or move a corner to fix them.';
        }
      }
    }
    final area = geographicArea(points);
    if (!area.isFinite || area < 1) {
      return 'Draw a pond with an area of at least 1 m².';
    }
    if (area > maxAreaSquareMeters) {
      return 'This boundary is too large for one pond. Zoom in and redraw.';
    }
    return null;
  }

  static bool _samePoint(LatLng a, LatLng b) =>
      a.latitude == b.latitude && a.longitude == b.longitude;

  static bool _intersects(LatLng a, LatLng b, LatLng c, LatLng d) {
    double cross(LatLng p, LatLng q, LatLng r) =>
        (q.longitude - p.longitude) * (r.latitude - p.latitude) -
        (q.latitude - p.latitude) * (r.longitude - p.longitude);
    bool onSegment(LatLng p, LatLng q, LatLng r) =>
        r.longitude >= math.min(p.longitude, q.longitude) &&
        r.longitude <= math.max(p.longitude, q.longitude) &&
        r.latitude >= math.min(p.latitude, q.latitude) &&
        r.latitude <= math.max(p.latitude, q.latitude);
    final abC = cross(a, b, c), abD = cross(a, b, d);
    final cdA = cross(c, d, a), cdB = cross(c, d, b);
    if (((abC > 0 && abD < 0) || (abC < 0 && abD > 0)) &&
        ((cdA > 0 && cdB < 0) || (cdA < 0 && cdB > 0))) {
      return true;
    }
    const epsilon = 1e-14;
    return (abC.abs() < epsilon && onSegment(a, b, c)) ||
        (abD.abs() < epsilon && onSegment(a, b, d)) ||
        (cdA.abs() < epsilon && onSegment(c, d, a)) ||
        (cdB.abs() < epsilon && onSegment(c, d, b));
  }
}
