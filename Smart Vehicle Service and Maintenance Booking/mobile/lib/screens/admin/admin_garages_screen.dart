import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/admin.dart';
import '../../models/garage.dart';
import '../../services/admin_api.dart';
import '../../services/api_client.dart';
import '../../state/admin_changes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'admin_garage_details_screen.dart';
import 'admin_widgets.dart';
import '../../widgets/glass.dart';

/// Admin tab: the garage verification queue and all garages by status.
class AdminGaragesScreen extends StatefulWidget {
  const AdminGaragesScreen({super.key});

  @override
  State<AdminGaragesScreen> createState() => _AdminGaragesScreenState();
}

class _AdminGaragesScreenState extends State<AdminGaragesScreen> {
  static const _filters = <GarageStatus?, String>{
    GarageStatus.pending: 'Waiting',
    GarageStatus.verified: 'Verified',
    GarageStatus.suspended: 'Suspended',
    GarageStatus.rejected: 'Rejected',
    null: 'All',
  };

  final _search = TextEditingController();
  Timer? _debounce;
  GarageStatus? _status = GarageStatus.pending;
  List<AdminGarage> _garages = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;
  late final AdminChanges _changes;

  @override
  void initState() {
    super.initState();
    _changes = context.read<AdminChanges>()..addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await context.read<AdminApi>().garages(status: _status, search: _search.text);
      if (mounted && id == _requestId) setState(() => _garages = list);
    } on ApiException catch (e) {
      if (mounted && id == _requestId) setState(() => _error = e.message);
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
      appBar: AppBar(title: const Text('Garage verification')),
      body: Column(
        children: [
          AdminSearchField(
            controller: _search,
            hint: 'Search garage, area or owner',
            onChanged: _onSearchChanged,
            onClear: () {
              _search.clear();
              _load();
            },
          ),
          FilterChips<GarageStatus?>(
            options: _filters,
            selected: _status,
            onSelected: (s) {
              setState(() => _status = s);
              _load();
            },
          ),
          const SizedBox(height: 4),
          Expanded(child: RefreshIndicator(onRefresh: _load, child: _list())),
        ],
      ),
    );
  }

  Widget _list() {
    if (_loading && _garages.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load garages', message: _error),
        Center(child: TextButton(onPressed: _load, child: const Text('Try again'))),
      ]);
    }
    if (_garages.isEmpty) {
      return ListView(children: [
        EmptyState(
          icon: _status == GarageStatus.pending ? Icons.task_alt : Icons.search_off,
          title: _status == GarageStatus.pending ? 'No garages waiting' : 'No garages found',
          message: _status == GarageStatus.pending ? 'New garage sign-ups will appear here for review.' : null,
        ),
      ]);
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomInset(context)),
      itemCount: _garages.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        final g = _garages[i];
        return AdminGarageCard(
          key: Key('admin-garage-${g.id}'),
          garage: g,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => AdminGarageDetailsScreen(garageId: g.id, initial: g)),
          ),
        );
      },
    );
  }
}

class AdminGarageCard extends StatelessWidget {
  const AdminGarageCard({super.key, required this.garage, this.onTap});

  final AdminGarage garage;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final g = garage.garage;
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(g.name, style: Theme.of(context).textTheme.titleMedium)),
              GarageStatusPill(g.status),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [if (g.area != null) g.area!, g.address].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.person_outline, size: 16, color: AppColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${garage.ownerName} · ${garage.serviceCount} service${garage.serviceCount == 1 ? '' : 's'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (g.status == GarageStatus.pending && garage.createdAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Waiting since ${formatDate(garage.createdAt!)}',
              style: const TextStyle(color: AppColors.pending, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ] else if (g.statusNote != null) ...[
            const SizedBox(height: 4),
            Text(
              g.statusNote!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.error, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
