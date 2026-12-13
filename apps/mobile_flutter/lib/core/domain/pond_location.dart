class PondLocation {
  factory PondLocation(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      throw const FormatException('Choose a valid pond location.');
    }
    return PondLocation._(latitude, longitude);
  }

  const PondLocation._(this.latitude, this.longitude);
  final double latitude, longitude;

  static PondLocation? fromRow(Map<String, dynamic> row) {
    final lat = row['pin_latitude'], lng = row['pin_longitude'];
    if (lat == null && lng == null) return null;
    if (lat is! num || lng is! num) {
      throw const FormatException('The saved pond location is invalid.');
    }
    return PondLocation(lat.toDouble(), lng.toDouble());
  }

  Map<String, double> get fields => {
    'pin_latitude': latitude,
    'pin_longitude': longitude,
  };

  String get label =>
      '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';

  @override
  bool operator ==(Object other) =>
      other is PondLocation &&
      latitude == other.latitude &&
      longitude == other.longitude;
  @override
  int get hashCode => Object.hash(latitude, longitude);
}
