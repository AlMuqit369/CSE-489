import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';

import '../models/geo.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/shop_map.dart';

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
      appBar: AppBar(backgroundColor: AppColors.mint, title: Text(widget.title)),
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
