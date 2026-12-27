import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models/geo.dart';
import '../theme/app_theme.dart';

/// How maps are drawn. Tests turn the OpenStreetMap tiles off (no network).
class MapSettings {
  const MapSettings({this.showTiles = true});

  final bool showTiles;
}

LatLng toLatLng(GeoPoint p) => LatLng(p.latitude, p.longitude);
GeoPoint toGeoPoint(LatLng p) => GeoPoint(p.latitude, p.longitude);

/// A pin on a [ShopMap].
class MapPin {
  const MapPin({required this.point, required this.icon, this.color = AppColors.primary, this.key, this.onTap, this.selected = false});

  final GeoPoint point;
  final IconData icon;
  final Color color;
  final Key? key;
  final VoidCallback? onTap;
  final bool selected;
}

/// An OpenStreetMap map (free, no API key) with pins. Set [interactive]
/// false for small previews inside a page that scrolls.
class ShopMap extends StatelessWidget {
  const ShopMap({
    super.key,
    required this.center,
    this.zoom = 14,
    this.pins = const [],
    this.controller,
    this.interactive = true,
    this.onTap,
    this.onMoved,
    this.fitPins = false,
    this.fitPadding = const EdgeInsets.all(36),
    this.creditInset = 0,
  });

  /// Start zoomed so every pin is on screen (when there are two or more).
  final bool fitPins;

  /// Space kept around the pins when fitting (e.g. for cards over the map).
  final EdgeInsets fitPadding;

  final GeoPoint center;
  final double zoom;
  final List<MapPin> pins;
  final MapController? controller;
  final bool interactive;
  final ValueChanged<GeoPoint>? onTap;

  /// The centre after the user pans or zooms.
  final ValueChanged<GeoPoint>? onMoved;

  /// Lifts the map credit (which must stay visible) above a floating bar.
  final double creditInset;

  @override
  Widget build(BuildContext context) {
    final settings = context.read<MapSettings>();
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: toLatLng(center),
        initialZoom: zoom,
        initialCameraFit: fitPins && pins.length > 1
            ? CameraFit.coordinates(
                coordinates: [for (final p in pins) toLatLng(p.point)],
                padding: fitPadding,
                maxZoom: 15,
              )
            : null,
        minZoom: 4,
        maxZoom: 18,
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
        ),
        onTap: onTap == null ? null : (_, p) => onTap!(toGeoPoint(p)),
        onPositionChanged: onMoved == null ? null : (camera, _) => onMoved!(toGeoPoint(camera.center)),
      ),
      children: [
        if (settings.showTiles)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.cse489.smartvehicle.smart_vehicle_service',
          ),
        MarkerLayer(
          markers: [
            for (final p in pins)
              Marker(
                key: p.key,
                point: toLatLng(p.point),
                width: p.selected ? 52 : 42,
                height: p.selected ? 52 : 42,
                alignment: Alignment.topCenter,
                child: GestureDetector(
                  onTap: p.onTap,
                  child: Icon(p.icon, color: p.color, size: p.selected ? 52 : 42,
                      shadows: const [Shadow(color: Colors.black26, blurRadius: 4)]),
                ),
              ),
          ],
        ),
        Padding(
          padding: EdgeInsets.only(bottom: creditInset),
          child: SimpleAttributionLayer.singleLink(
            text: '© OpenStreetMap contributors',
            backgroundColor: const Color(0xCCFFFFFF),
          ),
        ),
      ],
    );
  }
}
