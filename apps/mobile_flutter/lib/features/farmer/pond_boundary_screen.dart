import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/data/pond_map_services.dart';
import '../../core/domain/pond_boundary.dart';

class PondBoundaryScreen extends StatefulWidget {
  const PondBoundaryScreen({
    super.key,
    this.initialBoundary,
    this.pondName,
    this.readOnly = false,
    this.savedAreaSquareMeters,
    this.locationSearch,
    this.locator,
    this.tileProvider,
  });
  final PondBoundary? initialBoundary;
  final String? pondName;
  final bool readOnly;
  final double? savedAreaSquareMeters;
  // Injectable services also let permission-denied and offline paths be tested.
  final PondLocationSearch? locationSearch;
  final Future<LatLng> Function({bool requestPermission})? locator;
  final TileProvider? tileProvider;

  @override
  State<PondBoundaryScreen> createState() => _PondBoundaryScreenState();
}

class _PondBoundaryScreenState extends State<PondBoundaryScreen> {
  final _map = MapController();
  final _mapKey = GlobalKey();
  final _searchText = TextEditingController();
  late final _search = widget.locationSearch ?? PondLocationSearch();
  late final List<LatLng> _points = [...?widget.initialBoundary?.points];
  List<MapSearchResult> _results = [];
  bool _drawing = false, _searching = false, _locating = false;
  bool _cameraTouched = false, _dirty = false, _leaving = false;
  bool _tileError = false;
  int _tileRetry = 0, _searchRequest = 0;
  String? _searchError;
  String _unit = 'acres';

  String? get _boundaryError => PondBoundary.validationError(_points);

  @override
  void dispose() {
    _map.dispose();
    _searchText.dispose();
    if (widget.locationSearch == null) _search.dispose();
    super.dispose();
  }

  Future<void> _locate({bool requested = false}) async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final position = await (widget.locator ?? locateFarmer)(
        requestPermission: requested,
      );
      if (!mounted || (!requested && _cameraTouched)) return;
      _map.move(position, 18);
      // Deliberately do not add GPS coordinates to _points.
    } catch (error) {
      if (mounted && requested) {
        final message = error is FormatException
            ? error.message
            : 'Could not get your location. Search or move the map to find your pond.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _findLocation() async {
    FocusScope.of(context).unfocus();
    final request = ++_searchRequest;
    setState(() {
      _searching = true;
      _searchError = null;
      _results = [];
    });
    try {
      final results = await _search.search(_searchText.text);
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _results = results;
        if (results.isEmpty) {
          _searchError =
              'No places found. Try a nearby town or latitude, longitude.';
        }
      });
    } catch (error) {
      if (mounted && request == _searchRequest) {
        setState(
          () => _searchError = error is FormatException
              ? error.message
              : 'Search could not connect. Try again or move the map manually.',
        );
      }
    } finally {
      if (mounted && request == _searchRequest) {
        setState(() => _searching = false);
      }
    }
  }

  void _selectLocation(MapSearchResult result) {
    _cameraTouched = true;
    _map.move(result.location, 16);
    setState(() {
      _results = [];
      _searchError = null;
    });
    FocusScope.of(context).unfocus();
  }

  void _addPoint(LatLng point) {
    if (!_drawing || widget.readOnly) return;
    if (_points.length >= PondBoundary.maxPoints) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '500 points is the maximum. Undo a point or confirm your boundary.',
          ),
        ),
      );
      return;
    }
    _cameraTouched = true;
    setState(() {
      _points.add(point);
      _dirty = true;
    });
  }

  Future<void> _clear() async {
    if (_points.isEmpty) return;
    final clear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear this boundary?'),
        content: const Text(
          'All corners will be removed so you can draw again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep boundary'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear boundary'),
          ),
        ],
      ),
    );
    if (clear == true && mounted) {
      setState(() {
        _points.clear();
        _drawing = true;
        _dirty = true;
      });
    }
  }

  Future<void> _leave({PondBoundary? result}) async {
    setState(() => _leaving = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop(result);
  }

  Future<void> _askToLeave() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard boundary changes?'),
        content: const Text(
          'Confirm the boundary to keep your changes, or discard them to go back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep drawing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) await _leave();
  }

  void _fitBoundary() {
    if (_points.isEmpty) return;
    _cameraTouched = true;
    if (_points.length == 1) {
      _map.move(_points.first, 18);
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(_points),
        padding: const EdgeInsets.all(70),
        maxZoom: 20,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final valid = _boundaryError == null;
    final squareMeters = widget.readOnly && widget.savedAreaSquareMeters != null
        ? widget.savedAreaSquareMeters!
        : PondBoundary.geographicArea(_points);
    final displayArea = switch (_unit) {
      'hectares' => squareMeters / 10000,
      'm²' => squareMeters,
      _ => squareMeters / PondBoundary.squareMetersPerAcre,
    };
    return PopScope(
      canPop: !_dirty || _leaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_askToLeave());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.readOnly ? 'Pond boundary' : 'Locate pond',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                widget.pondName?.trim().isNotEmpty == true
                    ? widget.pondName!.trim()
                    : 'Mark the pond you farm',
                style: const TextStyle(fontSize: 12, color: AquaColors.muted),
              ),
            ],
          ),
          actions: const [
            Padding(
              padding: EdgeInsets.only(right: 16),
              child: Icon(
                Icons.satellite_alt_outlined,
                color: AquaColors.brand,
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: SizedBox(
                // Keep the map usable when the keyboard opens or the phone rotates.
                height: math.max(
                  constraints.maxHeight,
                  (widget.readOnly ? 460.0 : 620.0) +
                      (_results.isEmpty ? 0 : 180),
                ),
                child: Column(
                  children: [
                    if (!widget.readOnly)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                        child: Column(
                          children: [
                            TextField(
                              key: const ValueKey('map-search'),
                              controller: _searchText,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _findLocation(),
                              decoration: InputDecoration(
                                hintText:
                                    'Village, town or latitude, longitude',
                                hintStyle: const TextStyle(fontSize: 13),
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: _searching
                                    ? const Padding(
                                        padding: EdgeInsets.all(16),
                                        child: SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      )
                                    : IconButton(
                                        tooltip: 'Search location',
                                        onPressed: _findLocation,
                                        icon: const Icon(Icons.arrow_forward),
                                      ),
                              ),
                            ),
                            if (_searchError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  _searchError!,
                                  style: const TextStyle(
                                    color: AquaColors.danger,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            if (_results.isNotEmpty)
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxHeight: 180,
                                ),
                                child: ListView(
                                  shrinkWrap: true,
                                  children: [
                                    for (final result in _results)
                                      ListTile(
                                        dense: true,
                                        leading: const Icon(
                                          Icons.location_on_outlined,
                                        ),
                                        title: Text(result.label),
                                        onTap: () => _selectLocation(result),
                                      ),
                                    const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Text(
                                        'Search by Esri',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: AquaColors.muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          // Browser semantics can synthesize a tap at the
                          // center of a gesture area, losing the actual map
                          // coordinate. Keep raw pointer input on the map;
                          // all map controls remain separate semantic buttons.
                          ExcludeSemantics(
                            child: FlutterMap(
                              key: _mapKey,
                              mapController: _map,
                              options: MapOptions(
                                initialCenter:
                                    widget.initialBoundary?.centroid ??
                                    const LatLng(16.54, 81.52),
                                initialZoom: widget.initialBoundary == null
                                    ? 12
                                    : 18,
                                initialCameraFit: widget.initialBoundary == null
                                    ? null
                                    : CameraFit.bounds(
                                        bounds: LatLngBounds.fromPoints(
                                          _points,
                                        ),
                                        padding: const EdgeInsets.all(70),
                                        maxZoom: 20,
                                      ),
                                minZoom: 3,
                                maxZoom: 22,
                                backgroundColor: const Color(0xFF1B3538),
                                interactionOptions: const InteractionOptions(
                                  flags:
                                      InteractiveFlag.all &
                                      ~InteractiveFlag.rotate,
                                ),
                                onMapReady: () {
                                  if (widget.initialBoundary == null) {
                                    unawaited(_locate());
                                  }
                                },
                                onPositionChanged: (_, hasGesture) {
                                  if (hasGesture) _cameraTouched = true;
                                },
                                onTap: (_, point) => _addPoint(point),
                              ),
                              children: [
                                TileLayer(
                                  key: ValueKey(_tileRetry),
                                  urlTemplate: PondMapConfig.satelliteTileUrl,
                                  tileProvider: widget.tileProvider,
                                  userAgentPackageName:
                                      'com.aqualedger.aqualedger_mobile',
                                  maxNativeZoom: 19,
                                  maxZoom: 22,
                                  errorTileCallback: (_, _, _) {
                                    if (!_tileError && mounted) {
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                            if (mounted && !_tileError) {
                                              setState(() => _tileError = true);
                                            }
                                          });
                                    }
                                  },
                                ),
                                if (_points.length >= 3)
                                  PolygonLayer(
                                    polygons: [
                                      Polygon(
                                        points: List.of(_points),
                                        color:
                                            (valid
                                                    ? const Color(0xFF2EE7BD)
                                                    : AquaColors.danger)
                                                .withValues(alpha: .24),
                                        borderColor: valid
                                            ? const Color(0xFF7BFFDA)
                                            : const Color(0xFFFF8A8A),
                                        borderStrokeWidth: 3,
                                      ),
                                    ],
                                  ),
                                if (_points.length == 2)
                                  PolylineLayer(
                                    polylines: [
                                      Polyline(
                                        points: List.of(_points),
                                        strokeWidth: 3,
                                        color: const Color(0xFF7BFFDA),
                                      ),
                                    ],
                                  ),
                                MarkerLayer(
                                  markers: [
                                    for (var i = 0; i < _points.length; i++)
                                      Marker(
                                        point: _points[i],
                                        width: 40,
                                        height: 40,
                                        child: GestureDetector(
                                          key: ValueKey('boundary-point-$i'),
                                          onTap:
                                              () {}, // Tapping a corner never creates another point.
                                          onPanUpdate: widget.readOnly
                                              ? null
                                              : (details) {
                                                  final box =
                                                      _mapKey.currentContext!
                                                              .findRenderObject()!
                                                          as RenderBox;
                                                  final offset = box
                                                      .globalToLocal(
                                                        details.globalPosition,
                                                      );
                                                  final point = _map.camera
                                                      .screenOffsetToLatLng(
                                                        offset,
                                                      );
                                                  setState(() {
                                                    _points[i] = point;
                                                    _dirty = true;
                                                  });
                                                },
                                          child: Semantics(
                                            label:
                                                'Boundary point ${i + 1}. Drag to move.',
                                            child: Center(
                                              child: Container(
                                                width: 26,
                                                height: 26,
                                                decoration: BoxDecoration(
                                                  color: AquaColors.brand,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: 2,
                                                  ),
                                                  boxShadow: const [
                                                    BoxShadow(
                                                      color: Colors.black38,
                                                      blurRadius: 6,
                                                    ),
                                                  ],
                                                ),
                                                alignment: Alignment.center,
                                                child: Text(
                                                  '${i + 1}',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            top: 12,
                            left: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xE612212B),
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _drawing
                                        ? Icons.edit_location_alt_outlined
                                        : Icons.satellite_alt_outlined,
                                    color: const Color(0xFF7BFFDA),
                                    size: 16,
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    _drawing
                                        ? 'Tap around the pond'
                                        : 'Satellite view',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: 12,
                            right: 12,
                            child: Column(
                              children: [
                                _MapButton(
                                  tooltip: 'Current location',
                                  icon: Icons.my_location,
                                  loading: _locating,
                                  onPressed: _locating
                                      ? null
                                      : () => _locate(requested: true),
                                ),
                                const SizedBox(height: 8),
                                _MapButton(
                                  tooltip: 'Zoom in',
                                  icon: Icons.add,
                                  onPressed: () {
                                    _cameraTouched = true;
                                    _map.move(
                                      _map.camera.center,
                                      (_map.camera.zoom + 1).clamp(3, 22),
                                    );
                                  },
                                ),
                                _MapButton(
                                  tooltip: 'Zoom out',
                                  icon: Icons.remove,
                                  onPressed: () {
                                    _cameraTouched = true;
                                    _map.move(
                                      _map.camera.center,
                                      (_map.camera.zoom - 1).clamp(3, 22),
                                    );
                                  },
                                ),
                                if (_points.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  _MapButton(
                                    tooltip: 'Show full boundary',
                                    icon: Icons.fit_screen,
                                    onPressed: _fitBoundary,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (_tileError)
                            Positioned(
                              left: 12,
                              right: 68,
                              bottom: 12,
                              child: Material(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Some imagery could not load. Check your connection or zoom out.',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                      TextButton(
                                        onPressed: () => setState(() {
                                          _tileError = false;
                                          _tileRetry++;
                                        }),
                                        child: const Text('Retry imagery'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Always-visible imagery attribution stays outside the map controls.
                    Material(
                      color: const Color(0xFF12212B),
                      child: InkWell(
                        onTap: () =>
                            launchUrl(Uri.parse(PondMapConfig.attributionUrl)),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                color: Colors.white70,
                                size: 12,
                              ),
                              SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  PondMapConfig.attribution,
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 9,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'POND AREA',
                                      style: TextStyle(
                                        fontSize: 10,
                                        letterSpacing: 1,
                                        color: AquaColors.muted,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        Flexible(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              valid
                                                  ? displayArea.toStringAsFixed(
                                                      _unit == 'm²' ? 0 : 2,
                                                    )
                                                  : '—',
                                              key: const ValueKey(
                                                'boundary-area',
                                              ),
                                              style: const TextStyle(
                                                fontSize: 28,
                                                fontWeight: FontWeight.w800,
                                                color: AquaColors.brand,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        SizedBox(
                                          width: 104,
                                          child: DropdownButton<String>(
                                            value: _unit,
                                            isExpanded: true,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              color: AquaColors.ink,
                                            ),
                                            underline: const SizedBox(),
                                            items: ['acres', 'hectares', 'm²']
                                                .map(
                                                  (unit) => DropdownMenuItem(
                                                    value: unit,
                                                    child: Text(unit),
                                                  ),
                                                )
                                                .toList(),
                                            onChanged: (value) =>
                                                setState(() => _unit = value!),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${_points.length}',
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Text(
                                    'Boundary points',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AquaColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          if (!widget.readOnly) ...[
                            Text(
                              _points.isEmpty
                                  ? 'Find your pond, then tap Draw boundary. GPS is optional.'
                                  : _boundaryError ??
                                        'This is the area you are saving. Drag corners to refine it.',
                              style: TextStyle(
                                fontSize: 12,
                                color: _points.length >= 3 && !valid
                                    ? AquaColors.danger
                                    : AquaColors.muted,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size(0, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                    ),
                                    onPressed: () => setState(() {
                                      _drawing = !_drawing;
                                      _cameraTouched = true;
                                    }),
                                    icon: Icon(
                                      _drawing
                                          ? Icons.pan_tool_outlined
                                          : Icons.draw_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _drawing
                                          ? 'Explore map'
                                          : 'Draw boundary',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Undo last point',
                                  onPressed: _points.isEmpty
                                      ? null
                                      : () => setState(() {
                                          _points.removeLast();
                                          _dirty = true;
                                        }),
                                  icon: const Icon(Icons.undo),
                                ),
                                TextButton(
                                  onPressed: _points.isEmpty ? null : _clear,
                                  child: const Text('Clear'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const ValueKey('confirm-boundary'),
                                onPressed: valid
                                    ? () =>
                                          _leave(result: PondBoundary(_points))
                                    : null,
                                icon: const Icon(
                                  Icons.check_circle_outline,
                                  size: 20,
                                ),
                                label: const Text('Confirm Pond Boundary'),
                              ),
                            ),
                            const SizedBox(height: 5),
                            const Center(
                              child: Text(
                                'Area preview · final area verified when you save',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AquaColors.muted,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.loading = false,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool loading;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(12),
    elevation: 2,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, color: AquaColors.brand),
    ),
  );
}
