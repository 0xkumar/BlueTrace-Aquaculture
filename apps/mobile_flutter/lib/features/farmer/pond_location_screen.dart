import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/data/pond_map_services.dart';
import '../../core/domain/pond_location.dart';

class PondLocationScreen extends StatefulWidget {
  const PondLocationScreen({
    super.key,
    this.initialLocation,
    this.pondName,
    this.locationSearch,
    this.locator,
    this.tileProvider,
  });
  final PondLocation? initialLocation;
  final String? pondName;
  final PondLocationSearch? locationSearch;
  final Future<LatLng> Function({bool requestPermission})? locator;
  final TileProvider? tileProvider;
  @override
  State<PondLocationScreen> createState() => _PondLocationScreenState();
}

class _PondLocationScreenState extends State<PondLocationScreen> {
  final map = MapController();
  final query = TextEditingController();
  late final search = widget.locationSearch ?? PondLocationSearch();
  late PondLocation? selected = widget.initialLocation;
  List<MapSearchResult> results = [];
  String? error;
  bool searching = false, locating = false, tileError = false;
  bool leaving = false, askingToLeave = false;
  int request = 0, tileRetry = 0;
  int cameraRevision = 0;

  @override
  void dispose() {
    map.dispose();
    query.dispose();
    if (widget.locationSearch == null) search.dispose();
    super.dispose();
  }

  Future<void> find() async {
    FocusScope.of(context).unfocus();
    final revision = ++request;
    setState(() {
      searching = true;
      error = null;
      results = [];
    });
    try {
      final found = await search.search(query.text);
      if (!mounted || revision != request) return;
      setState(() {
        results = found;
        if (found.isEmpty) {
          error = 'No places found. Try a nearby town or coordinates.';
        }
      });
    } catch (e) {
      if (mounted && revision == request) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Search could not connect. Retry or move the map manually.',
        );
      }
    } finally {
      if (mounted && revision == request) setState(() => searching = false);
    }
  }

  Future<void> locate() async {
    if (locating) return;
    FocusScope.of(context).unfocus();
    setState(() => locating = true);
    final revision = cameraRevision;
    try {
      final point = await (widget.locator ?? locateFarmer)(
        requestPermission: true,
      );
      if (!mounted || revision != cameraRevision) return;
      map.move(point, 18);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException
                  ? e.message
                  : 'Could not get your location. Search or move the map manually.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  Future<void> finish(PondLocation? value) async {
    if (leaving) return;
    setState(() => leaving = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context, value);
  }

  Future<void> close() async {
    if (askingToLeave || leaving) return;
    if (selected == widget.initialLocation) {
      await finish(null);
      return;
    }
    askingToLeave = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard this location change?'),
        content: const Text('Your previously confirmed location will be kept.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    askingToLeave = false;
    if (mounted && discard == true) await finish(null);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: leaving || selected == widget.initialLocation,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) close();
    },
    child: Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Locate Pond'),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: close,
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: SizedBox(
              height: math.max(
                box.maxHeight,
                MediaQuery.textScalerOf(context).scale(14) > 19 ? 620 : 520,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    child: TextField(
                      key: const ValueKey('pond-location-search'),
                      controller: query,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => find(),
                      decoration: InputDecoration(
                        hintText: 'Village, town or latitude, longitude',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: searching
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : IconButton(
                                tooltip: 'Search location',
                                onPressed: find,
                                icon: const Icon(Icons.arrow_forward),
                              ),
                      ),
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        error!,
                        style: const TextStyle(color: AquaColors.danger),
                      ),
                    ),
                  if (results.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 120),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final result in results)
                            ListTile(
                              title: Text(result.label),
                              subtitle: const Text('Search by Esri'),
                              onTap: () {
                                cameraRevision++;
                                map.move(result.location, 17);
                                setState(() => results = []);
                              },
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Stack(
                      children: [
                        FlutterMap(
                          key: const ValueKey('pond-location-map'),
                          mapController: map,
                          options: MapOptions(
                            initialCenter: selected == null
                                ? const LatLng(16.54, 81.52)
                                : LatLng(
                                    selected!.latitude.clamp(-85, 85),
                                    selected!.longitude,
                                  ),
                            initialZoom: selected == null ? 12 : 18,
                            minZoom: 3,
                            maxZoom: 21,
                            interactionOptions: const InteractionOptions(
                              flags:
                                  InteractiveFlag.all & ~InteractiveFlag.rotate,
                            ),
                            onTap: (_, point) {
                              cameraRevision++;
                              FocusScope.of(context).unfocus();
                              setState(
                                () => selected = PondLocation(
                                  point.latitude,
                                  point.longitude,
                                ),
                              );
                            },
                            onPositionChanged: (_, hasGesture) {
                              if (hasGesture) cameraRevision++;
                            },
                          ),
                          children: [
                            TileLayer(
                              key: ValueKey('pond-location-tiles-$tileRetry'),
                              urlTemplate: PondMapConfig.satelliteTileUrl,
                              userAgentPackageName:
                                  'com.aqualedger.aqualedger_mobile',
                              tileProvider: widget.tileProvider,
                              maxNativeZoom: 19,
                              errorTileCallback: (_, _, _) {
                                if (!tileError) {
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted) {
                                      setState(() => tileError = true);
                                    }
                                  });
                                }
                              },
                            ),
                            if (selected != null)
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: LatLng(
                                      selected!.latitude,
                                      selected!.longitude,
                                    ),
                                    width: 48,
                                    height: 48,
                                    alignment: Alignment.topCenter,
                                    child: Semantics(
                                      label: 'Selected pond location',
                                      child: const Icon(
                                        Icons.location_pin,
                                        key: ValueKey('pond-location-pin'),
                                        size: 48,
                                        color: Color(0xFFD63C35),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        Positioned(
                          top: 12,
                          right: 12,
                          child: Column(
                            children: [
                              mapButton(
                                'Current location',
                                locating
                                    ? Icons.hourglass_top
                                    : Icons.my_location,
                                locating ? null : locate,
                              ),
                              const SizedBox(height: 8),
                              mapButton(
                                'Zoom in',
                                Icons.add,
                                () => map.move(
                                  map.camera.center,
                                  (map.camera.zoom + 1).clamp(3, 21),
                                ),
                              ),
                              const SizedBox(height: 8),
                              mapButton(
                                'Zoom out',
                                Icons.remove,
                                () => map.move(
                                  map.camera.center,
                                  (map.camera.zoom - 1).clamp(3, 21),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (tileError)
                          Positioned(
                            left: 8,
                            right: 72,
                            top: 8,
                            child: Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text('Map imagery could not load.'),
                                    TextButton(
                                      onPressed: () => setState(() {
                                        tileError = false;
                                        tileRetry++;
                                      }),
                                      child: const Text('Retry map'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Material(
                            color: Colors.white.withValues(alpha: .94),
                            child: InkWell(
                              onTap: () => launchUrl(
                                Uri.parse(PondMapConfig.attributionUrl),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                child: Text(
                                  PondMapConfig.attribution,
                                  style: TextStyle(fontSize: 10),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          widget.pondName?.trim().isNotEmpty == true
                              ? widget.pondName!.trim()
                              : 'Pond location',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          selected?.label ??
                              'Tap the map to place your pond pin.',
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          key: const ValueKey('confirm-pond-location'),
                          onPressed: selected == null
                              ? null
                              : () => finish(selected),
                          child: const Text('Confirm Location'),
                        ),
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

  Widget mapButton(String label, IconData icon, VoidCallback? onPressed) =>
      Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: IconButton(
          tooltip: label,
          onPressed: onPressed,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(icon, color: AquaColors.brand),
        ),
      );
}
