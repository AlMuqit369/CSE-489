import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../reviews/review_widgets.dart';
import 'garage_details_screen.dart';

/// Customer tab: search garages by name/area and filter by service.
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
      final garages = await _api.search(query: _search.text, serviceId: _serviceId);
      if (!mounted || id != _requestId) return;
      setState(() => _garages = garages);
    } on ApiException catch (e) {
      if (!mounted || id != _requestId) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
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
          const SizedBox(height: 4),
          Expanded(child: RefreshIndicator(onRefresh: _load, child: _results())),
        ],
      ),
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
          message: 'Try a different name, area or service.',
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
            '${_garages.length} garage${_garages.length == 1 ? '' : 's'} found',
            style: const TextStyle(color: AppColors.muted),
          );
        }
        final g = _garages[i - 1];
        return GarageCard(
          garage: g,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => GarageDetailsScreen(garageId: g.id, initial: g)),
          ),
        );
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
