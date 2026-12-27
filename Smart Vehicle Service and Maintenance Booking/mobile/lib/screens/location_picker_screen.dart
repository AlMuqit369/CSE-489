import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';

import '../models/geo.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/shop_map.dart';
import '../widgets/glass.dart';

/// Opens the picker for "where you are" (used when GPS is not available).
Future<GeoPoint?> pickMyLocation(BuildContext context, {GeoPoint? initial}) {
  return Navigator.of(context).push<GeoPoint>(MaterialPageRoute(
    builder: (_) => LocationPickerScreen(
      initial: initial,
      title: 'Your location',
      hint: 'Move the map so the pin is where you are (or where the car is).',
    ),
  ));
}

/// "Near me": the phone's location, or when GPS is off or not allowed, a
/// dialog offering to pick it on the map. Returns the point and whether it
/// came from GPS, or null when the user gave up. [onGpsFailed] runs before
/// the dialog (e.g. to stop a spinner).
Future<(GeoPoint, bool)?> askMyLocation(
  BuildContext context, {
  GeoPoint? initial,
  VoidCallback? onGpsFailed,
}) async {
  try {
    final here = await context.read<LocationService>().current();
    return (here, true);
  } on LocationException catch (e) {
    if (!context.mounted) return null;
    onGpsFailed?.call();
    final pick = await showGlassDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Location not available'),
        content: Text(e.message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('near-pick-on-map'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Pick on map'),
          ),
        ],
      ),
    );
    if (pick != true || !context.mounted) return null;
    final picked = await pickMyLocation(context, initial: initial);
    return picked == null ? null : (picked, false);
  }
}

/// Pick a point by moving the map under a fixed pin, or jump to the phone's
/// location. Pops with the chosen [GeoPoint]. Also the fallback when GPS is
/// off or not allowed.
class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key, this.initial, this.title = 'Pick the location', this.hint});

  final GeoPoint? initial;
  final String title;

  /// Shown above the map, e.g. "Move the map so the pin is on your shop."
  final String? hint;

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  final _map = MapController();
  late GeoPoint _center = widget.initial ?? GeoPoint.dhaka;
  bool _locating = false;

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    try {
      final here = await context.read<LocationService>().current();
      if (!mounted) return;
      _map.move(toLatLng(here), 17);
      setState(() => _center = here);
    } on LocationException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Text(
              widget.hint ?? 'Move the map so the pin is on the right place, or use your current location.',
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                ShopMap(
                  key: const Key('picker-map'),
                  controller: _map,
                  center: _center,
                  zoom: widget.initial == null ? 12 : 16,
                  onMoved: (p) => _center = p,
                  onTap: (p) {
                    _map.move(toLatLng(p), _map.camera.zoom);
                    setState(() => _center = p);
                  },
                ),
                // The pin stays in the middle; its tip marks the point.
                const IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: 44),
                      child: Icon(Icons.location_on, size: 44, color: AppColors.error),
                    ),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: FloatingActionButton.small(
                    key: const Key('picker-my-location'),
                    heroTag: null,
                    tooltip: 'Use my location',
                    onPressed: _locating ? null : _useMyLocation,
                    child: _locating
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            minimum: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: FilledButton.icon(
              key: const Key('picker-confirm'),
              onPressed: () => Navigator.of(context).pop(_center),
              icon: const Icon(Icons.check),
              label: const Text('Use this location'),
            ),
          ),
        ],
      ),
    );
  }
}
