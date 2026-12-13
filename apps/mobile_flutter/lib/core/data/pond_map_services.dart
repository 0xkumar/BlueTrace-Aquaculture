import 'dart:async';
import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

abstract final class PondMapConfig {
  static const satelliteTileUrl = String.fromEnvironment(
    'SATELLITE_TILE_URL',
    defaultValue:
        'https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
  );
  static const attribution = String.fromEnvironment(
    'SATELLITE_ATTRIBUTION',
    defaultValue:
        'Esri, Maxar, Earthstar Geographics, and the GIS User Community',
  );
  static const attributionUrl = String.fromEnvironment(
    'SATELLITE_ATTRIBUTION_URL',
    defaultValue:
        'https://www.arcgis.com/home/item.html?id=10df2279f9684e4a9f6a7f08febac2a9',
  );
  static const searchUrl = String.fromEnvironment(
    'MAP_SEARCH_URL',
    defaultValue:
        'https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates',
  );
  static String get suggestUrl {
    const configured = String.fromEnvironment('MAP_SUGGEST_URL');
    return configured.isNotEmpty
        ? configured
        : Uri.parse(searchUrl).resolve('suggest').toString();
  }
}

class MapSearchResult {
  const MapSearchResult(this.label, this.location);
  final String label;
  final LatLng location;
}

class MapPlaceSuggestion {
  const MapPlaceSuggestion(this.label, {this.magicKey, this.location});
  final String label;
  final String? magicKey;
  final LatLng? location;
}

/// Search results only position the camera; they are never saved as pond data.
class PondLocationSearch {
  PondLocationSearch({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  LatLng? _coordinates(String query) {
    final trimmed = query.trim();
    final coordinates = trimmed.split(',');
    if (coordinates.length == 2) {
      final lat = double.tryParse(coordinates[0].trim());
      final lng = double.tryParse(coordinates[1].trim());
      if (lat != null && lng != null) {
        if (!lat.isFinite ||
            !lng.isFinite ||
            lat.abs() > 85 ||
            lng.abs() > 180) {
          throw const FormatException(
            'Enter latitude from −85 to 85 and longitude from −180 to 180.',
          );
        }
        return LatLng(lat, lng);
      }
    }
    return null;
  }

  Future<List<MapPlaceSuggestion>> suggest(String query, {LatLng? near}) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return [];
    final coordinates = _coordinates(trimmed);
    if (coordinates != null) {
      return [
        MapPlaceSuggestion(
          'Coordinates: ${coordinates.latitude}, ${coordinates.longitude}',
          location: coordinates,
        ),
      ];
    }
    final endpoint = Uri.parse(PondMapConfig.suggestUrl);
    final response = await _client
        .get(
          endpoint.replace(
            queryParameters: {
              ...endpoint.queryParameters,
              'f': 'json',
              'text': trimmed,
              'maxSuggestions': '5',
              if (near != null &&
                  near.latitude.isFinite &&
                  near.longitude.isFinite &&
                  near.latitude.abs() <= 85 &&
                  near.longitude.abs() <= 180)
                'location': '${near.longitude},${near.latitude}',
            },
          ),
        )
        .timeout(const Duration(seconds: 12));
    final data = _response(response);
    final suggestions = data['suggestions'];
    if (suggestions is! List) {
      throw const FormatException(
        'Place suggestions are unavailable. Try Search or move the map manually.',
      );
    }
    final seen = <String>{};
    return [
      for (final item in suggestions)
        if (item is Map &&
            item['isCollection'] != true &&
            item['text'] is String &&
            (item['text'] as String).trim().isNotEmpty &&
            item['magicKey'] is String &&
            (item['magicKey'] as String).isNotEmpty &&
            seen.add(item['text'] as String))
          MapPlaceSuggestion(
            item['text'] as String,
            magicKey: item['magicKey'] as String,
          ),
    ].take(5).toList();
  }

  Future<MapSearchResult> resolve(MapPlaceSuggestion suggestion) async {
    if (suggestion.location != null) {
      return MapSearchResult(suggestion.label, suggestion.location!);
    }
    if (suggestion.label.trim().isEmpty ||
        suggestion.magicKey?.isNotEmpty != true) {
      throw const FormatException('Choose a valid place suggestion.');
    }
    final results = await _candidates(
      suggestion.label,
      magicKey: suggestion.magicKey,
    );
    if (results.isEmpty) {
      throw const FormatException(
        'That place could not be located. Try another suggestion or Search.',
      );
    }
    return results.first;
  }

  Future<List<MapSearchResult>> search(String query) async {
    final trimmed = query.trim();
    final coordinates = _coordinates(trimmed);
    if (coordinates != null) {
      return [
        MapSearchResult(
          'Coordinates: ${coordinates.latitude}, ${coordinates.longitude}',
          coordinates,
        ),
      ];
    }
    if (trimmed.length < 3) {
      throw const FormatException(
        'Enter at least 3 letters, or latitude, longitude.',
      );
    }
    return _candidates(trimmed);
  }

  Map<String, dynamic> _response(http.Response response) {
    if (response.statusCode != 200) {
      throw const FormatException(
        'Search is unavailable. Try again or move the map manually.',
      );
    }
    final Object? data;
    try {
      data = jsonDecode(response.body);
    } on FormatException {
      throw const FormatException(
        'Search is unavailable. Try again or move the map manually.',
      );
    }
    if (data is! Map<String, dynamic> || data['error'] != null) {
      throw const FormatException(
        'Search is unavailable. Try coordinates or move the map manually.',
      );
    }
    return data;
  }

  Future<List<MapSearchResult>> _candidates(
    String text, {
    String? magicKey,
  }) async {
    final endpoint = Uri.parse(PondMapConfig.searchUrl);
    final response = await _client
        .get(
          endpoint.replace(
            queryParameters: {
              ...endpoint.queryParameters,
              'f': 'json',
              'SingleLine': text,
              'magicKey': ?magicKey,
              'outSR': '4326',
              'maxLocations': '5',
              'forStorage': 'false',
            },
          ),
        )
        .timeout(const Duration(seconds: 12));
    final data = _response(response);
    return (data['candidates'] as List? ?? [])
        .map((item) {
          final location = item['location'] as Map<String, dynamic>;
          return MapSearchResult(
            item['address'] as String,
            LatLng(
              (location['y'] as num).toDouble(),
              (location['x'] as num).toDouble(),
            ),
          );
        })
        .where(
          (item) =>
              item.location.latitude.abs() <= 85 &&
              item.location.longitude.abs() <= 180,
        )
        .toList();
  }

  void dispose() => _client.close();
}

/// Location is a one-time camera aid, never a boundary or an ongoing tracker.
Future<LatLng> locateFarmer({bool requestPermission = false}) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw const FormatException(
      'Location is off. Search for your village or move the map manually.',
    );
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied && requestPermission) {
    permission = await Geolocator.requestPermission();
  }
  if (permission != LocationPermission.whileInUse &&
      permission != LocationPermission.always) {
    throw const FormatException(
      'Location access is optional. Search for your village or move the map manually.',
    );
  }
  final position = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 12),
    ),
  );
  return LatLng(position.latitude, position.longitude);
}
