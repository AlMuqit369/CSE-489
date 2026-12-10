import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance.dart';
import '../../models/vehicle.dart';
import '../../services/api_client.dart';
import '../../services/vehicle_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'maintenance_widgets.dart';
import 'service_record_form_screen.dart';

/// A vehicle's full service history, newest first, with what it has cost.
class ServiceHistoryScreen extends StatefulWidget {
  const ServiceHistoryScreen({super.key, required this.vehicle});

  final Vehicle vehicle;

  @override
  State<ServiceHistoryScreen> createState() => _ServiceHistoryScreenState();
}

class _ServiceHistoryScreenState extends State<ServiceHistoryScreen> {
  List<ServiceRecord>? _history;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final h = await context.read<VehicleApi>().history(widget.vehicle.id);
      if (mounted) {
        setState(() {
          _history = h;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _open([ServiceRecord? r]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ServiceRecordFormScreen(vehicle: widget.vehicle, record: r)),
    );
    if (changed == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final h = _history;
    Widget body;
    if (h == null) {
      body = _error == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load the history', message: _error)]);
    } else if (h.isEmpty) {
      body = ListView(children: const [
        EmptyState(icon: Icons.history, title: 'No services yet', message: 'Log a service, or book one in the app.'),
      ]);
    } else {
      final spent = h.fold<double>(0, (a, r) => a + (r.cost ?? 0));
      final warranties = h.where((r) => r.underWarranty).length;
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
        children: [
          Text(
            [
              h.length == 1 ? '1 service' : '${h.length} services',
              if (spent > 0) '${formatBdt(spent)} spent',
              if (warranties > 0) '$warranties under warranty',
            ].join(' · '),
            key: const Key('history-summary'),
            style: const TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          for (final r in h)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ServiceRecordTile(record: r, onTap: r.fromBooking ? null : () => _open(r)),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text('${widget.vehicle.displayName} history'),
      ),
      body: RefreshIndicator(onRefresh: _load, child: body),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('history-log'),
        onPressed: () => _open(),
        icon: const Icon(Icons.post_add),
        label: const Text('Log a service'),
      ),
    );
  }
}
