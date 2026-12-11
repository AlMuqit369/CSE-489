import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../models/geo.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../services/location_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/shop_map.dart';
import '../location_picker_screen.dart';
import '../reviews/review_widgets.dart';
import 'garage_details_screen.dart';

/// Customer tab: search garages by name/area, filter by service, and with
/// "Near me" see how far each one is, nearest first, as a list or on a map.
class FindGarageScreen extends StatefulWidget {
  const FindGarageScreen({super.key});

  @override
  State<FindGarageScreen> createState() => _FindGarageScreenState();
}

class _FindGarageScreenState extends State<FindGarageScreen> {
  final _search = TextEditingController();
  Timer? _debounce;

  List<ServiceCategory> _categories = const [];
  int? _serviceId;

  /// The customer's position (GPS or picked on the map), or null.
  GeoPoint? _here;
  bool _hereFromGps = false;
  bool _locating = false;
  double? _maxKm;
  bool _showMap = false;
  int? _selectedId;

  List<Garage> _garages = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  GarageApi get _api => context.read<GarageApi>();

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final list = await _api.serviceCatalogue();
      if (mounted) setState(() => _categories = list);
    } on ApiException {
      // Filters are optional; the list still works without them.
    }
  }

  Future<void> _load() async {
    final id = ++_requestId; // ignore results of older, slower searches
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final garages = await _api.search(query: _search.text, serviceId: _serviceId, near: _here, maxKm: _maxKm);
      if (!mounted || id != _requestId) return;
      setState(() => _garages = garages);
    } on ApiException catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  Future<void> _nearMe() async {
    setState(() => _locating = true);
    try {
      final here = await context.read<LocationService>().current();
      if (!mounted) return;
      setState(() {
        _here = here;
        _hereFromGps = true;
      });
      _load();
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() => _locating = false);
      // GPS off or not allowed: offer to pick the location by hand.
      final pick = await showDialog<bool>(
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
      if (pick == true && mounted) await _pickLocation();
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickLocation() async {
    final picked = await Navigator.of(context).push<GeoPoint>(MaterialPageRoute(
      builder: (_) => LocationPickerScreen(
        initial: _here,
        title: 'Your location',
        hint: 'Move the map so the pin is where you are (or where the car is).',
      ),
    ));
    if (picked == null || !mounted) return;
    setState(() {
      _here = picked;
      _hereFromGps = false;
    });
    _load();
  }

  void _clearLocation() {
    setState(() {
      _here = null;
      _maxKm = null;
    });
    _load();
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _load);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: const Text('Find a garage'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: TextField(
              key: const Key('garage-search'),
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Search garage name or area',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          _load();
                        },
                      ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                _filterChip(null, 'All'),
                for (final c in _categories) _filterChip(c.id, c.name),
              ],
            ),
          ),
          _locationBar(),
          Expanded(
            child: _showMap && _garages.isNotEmpty
                ? _mapView()
                : RefreshIndicator(onRefresh: _load, child: _results()),
          ),
        ],
      ),
    );
  }

  Widget _locationBar() {
    final here = _here;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: here == null
                      ? OutlinedButton.icon(
                  key: const Key('near-me'),
                  onPressed: _locating ? null : _nearMe,
                  icon: _locating
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.near_me_outlined, size: 18),
                  label: const Text('Near me'),
                )
                      : InputChip(
                    key: const Key('near-chip'),
                    avatar: Icon(_hereFromGps ? Icons.my_location : Icons.pin_drop_outlined, size: 18),
                    label: Text(_hereFromGps ? 'Near me' : 'Near picked place', overflow: TextOverflow.ellipsis),
                    tooltip: 'Change the place',
                    onPressed: _pickLocation,
                    onDeleted: _clearLocation,
                    deleteButtonTooltipMessage: 'Stop sorting by distance',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SegmentedButton<bool>(
                key: const Key('garage-view'),
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.view_list_outlined, size: 18), tooltip: 'List'),
                  ButtonSegment(value: true, icon: Icon(Icons.map_outlined, size: 18), tooltip: 'Map'),
                ],
                selected: {_showMap},
                onSelectionChanged: (v) => setState(() => _showMap = v.first),
              ),
            ],
          ),
          if (here != null)
            Wrap(
              spacing: 6,
              children: [
                for (final km in const [null, 2.0, 5.0, 10.0])
                  ChoiceChip(
                    key: Key('within-${km?.toInt() ?? 'any'}'),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                    label: Text(km == null ? 'Any distance' : 'Within ${km.toInt()} km'),
                    selected: _maxKm == km,
                    onSelected: (_) {
                      setState(() => _maxKm = km);
                      _load();
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }

  void _open(Garage g) => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => GarageDetailsScreen(garageId: g.id, initial: g, near: _here)),
  );

  Widget _mapView() {
    final onMap = _garages.where((g) => g.location != null).toList();
    final selected = onMap.where((g) => g.id == _selectedId).firstOrNull;
    final center = _here ?? (onMap.isEmpty ? GeoPoint.dhaka : onMap.first.location!);
    return Stack(
      children: [
        ShopMap(
          key: const Key('garage-map'),
          center: center,
          zoom: 12,
          fitPins: true,
          fitPadding: const EdgeInsets.fromLTRB(48, 80, 48, 180), // room for the garage card
          onTap: (_) => setState(() => _selectedId = null),
          pins: [
            if (_here != null) MapPin(point: _here!, icon: Icons.person_pin_circle, color: AppColors.accent),
            for (final g in onMap)
              MapPin(
                key: Key('garage-pin-${g.id}'),
                point: g.location!,
                icon: Icons.location_on,
                color: AppColors.primary,
                selected: g.id == _selectedId,
                onTap: () => setState(() => _selectedId = g.id),
              ),
          ],
        ),
        if (onMap.length < _garages.length)
          Positioned(
            top: 8,
            left: 20,
            right: 20,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '${_garages.length - onMap.length} of ${_garages.length} not on the map yet',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            ),
          ),
        if (selected != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 28,
            child: GarageCard(key: const Key('garage-map-card'), garage: selected, onTap: () => _open(selected)),
          ),
      ],
    );
  }

  Widget _filterChip(int? id, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _serviceId == id,
        showCheckmark: false,
        onSelected: (_) {
          setState(() => _serviceId = id);
          _load();
        },
      ),
    );
  }

  Widget _results() {
    if (_loading && _garages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load garages', message: _error),
        Center(child: TextButton(onPressed: _load, child: const Text('Try again'))),
      ]);
    }
    if (_garages.isEmpty) {
      return ListView(children: const [
        EmptyState(
          icon: Icons.search_off,
          title: 'No garages found',
          message: 'Try a different name, area, service or distance.',
        ),
      ]);
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      itemCount: _garages.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Text(
            '${_garages.length} garage${_garages.length == 1 ? '' : 's'} found${_here == null ? '' : ', nearest first'}',
            style: const TextStyle(color: AppColors.muted),
          );
        }
        final g = _garages[i - 1];
        return GarageCard(garage: g, onTap: () => _open(g));
      },
    );
  }
}

class GarageCard extends StatelessWidget {
  const GarageCard({super.key, required this.garage, this.onTap});

  final Garage garage;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final from = garage.fromPrice;
    return AppCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.mintDeep,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.garage_outlined, color: AppColors.primary, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(garage.name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  [if (garage.area != null) garage.area!, garage.address].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 6),
                RatingBadge(average: garage.averageRating, count: garage.reviewCount),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    garage.isVerified
                        ? const StatusPill(label: 'Verified', color: AppColors.primary, icon: Icons.verified)
                        : StatusPill(label: garage.status.label, color: AppColors.accent),
                    Text(
                      '${garage.services.length} service${garage.services.length == 1 ? '' : 's'}',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                    if (garage.distanceLabel != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.near_me, size: 14, color: AppColors.primary),
                          const SizedBox(width: 2),
                          Text(
                            garage.distanceLabel!,
                            key: Key('garage-distance-${garage.id}'),
                            style: const TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (from != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text('From', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                Text(
                  formatBdt(from),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
