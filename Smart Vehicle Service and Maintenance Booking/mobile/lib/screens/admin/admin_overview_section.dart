import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/admin.dart';
import '../../models/app_user.dart';
import '../../models/garage.dart';
import '../../services/admin_api.dart';
import '../../services/api_client.dart';
import '../../state/admin_changes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'admin_widgets.dart';
import 'audit_log_screen.dart';

/// The admin's part of the Home tab: what needs attention, platform totals
/// and the latest admin actions.
class AdminOverviewSection extends StatefulWidget {
  const AdminOverviewSection({super.key, required this.onOpenGarages, this.onOpenServices});

  /// Switches to the Garages tab (the verification queue).
  final VoidCallback onOpenGarages;
  final VoidCallback? onOpenServices;

  @override
  State<AdminOverviewSection> createState() => _AdminOverviewSectionState();
}

class _AdminOverviewSectionState extends State<AdminOverviewSection> {
  AdminOverview? _overview;
  bool _loading = true;
  String? _error;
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
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final o = await context.read<AdminApi>().overview();
      if (mounted) setState(() => _overview = o);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _overview;
    final theme = Theme.of(context);
    if (o == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: _loading
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            : AppCard(
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_outlined, color: AppColors.error),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_error ?? 'Could not load the overview.')),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              ),
      );
    }

    final waiting = o.garages(GarageStatus.pending);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          key: const Key('admin-pending-tile'),
          onTap: widget.onOpenGarages,
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: (waiting > 0 ? AppColors.accent : AppColors.primary).withValues(alpha: 0.15),
                child: Icon(
                  waiting > 0 ? Icons.pending_actions : Icons.task_alt,
                  color: waiting > 0 ? AppColors.pending : AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      waiting == 0
                          ? 'No garages waiting'
                          : '$waiting garage${waiting == 1 ? '' : 's'} waiting for verification',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Text('Open the verification queue', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.muted),
            ],
          ),
        ),
        if (o.pendingServiceRequests > 0) ...[
          const SizedBox(height: 10),
          AppCard(
            key: const Key('admin-service-requests-tile'),
            onTap: widget.onOpenServices,
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.accent.withValues(alpha: 0.15),
                  child: const Icon(Icons.playlist_add, color: AppColors.pending),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${o.pendingServiceRequests} new service${o.pendingServiceRequests == 1 ? '' : 's'} to approve',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Text('Requested by shops', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text('Platform', style: theme.textTheme.titleMedium)),
            IconButton(
              key: const Key('admin-overview-refresh'),
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          // Tall enough for the optional third line (detail) on a 360-wide phone.
          childAspectRatio: 1.5,
          children: [
            _Stat(
              label: 'Verified garages',
              value: o.garages(GarageStatus.verified),
              icon: Icons.verified_outlined,
              detail: o.garages(GarageStatus.suspended) > 0 ? '${o.garages(GarageStatus.suspended)} suspended' : null,
            ),
            _Stat(label: 'Customers', value: o.users(UserRole.customer), icon: Icons.people_outline),
            _Stat(label: 'Garage owners', value: o.users(UserRole.garageOwner), icon: Icons.storefront_outlined),
            _Stat(
              label: 'Deactivated',
              value: o.inactiveUsers,
              icon: Icons.person_off_outlined,
              warn: o.inactiveUsers > 0,
            ),
            _Stat(
              label: 'Bookings today',
              value: o.bookingsToday,
              icon: Icons.today_outlined,
              detail: '${o.bookingsActive} active · ${o.bookingsTotal} total',
            ),
            _Stat(
              label: 'Services offered',
              value: o.servicesActive,
              icon: Icons.build_outlined,
              detail: o.servicesTotal > o.servicesActive ? '${o.servicesTotal - o.servicesActive} hidden' : null,
            ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text('Recent activity', style: theme.textTheme.titleMedium)),
            TextButton(
              key: const Key('admin-activity-all'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AuditLogScreen())),
              child: const Text('View all'),
            ),
          ],
        ),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: o.recentActivity.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No admin actions yet.', style: TextStyle(color: AppColors.muted)),
                )
              : Column(children: [for (final e in o.recentActivity) AuditEntryTile(entry: e)]),
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.icon, this.detail, this.warn = false});

  final String label;
  final int value;
  final IconData icon;
  final String? detail;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final color = warn ? AppColors.error : AppColors.primary;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Text('$value', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color)),
            ],
          ),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (detail != null)
            Text(detail!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ],
      ),
    );
  }
}
