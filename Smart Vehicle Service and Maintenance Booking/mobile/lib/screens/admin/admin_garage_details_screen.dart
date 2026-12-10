import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/admin.dart';
import '../../models/garage.dart';
import '../../services/admin_api.dart';
import '../../services/api_client.dart';
import '../../state/admin_changes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'admin_widgets.dart';

/// Admin view of one garage: profile, owner, services and status history,
/// with the verify / reject / suspend / reinstate actions.
class AdminGarageDetailsScreen extends StatefulWidget {
  const AdminGarageDetailsScreen({super.key, required this.garageId, this.initial});

  final int garageId;

  /// Shown while the full details load.
  final AdminGarage? initial;

  @override
  State<AdminGarageDetailsScreen> createState() => _AdminGarageDetailsScreenState();
}

class _AdminGarageDetailsScreenState extends State<AdminGarageDetailsScreen> {
  AdminGarage? _garage;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _garage = widget.initial;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final g = await context.read<AdminApi>().garage(widget.garageId);
      if (mounted) setState(() => _garage = g);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _change(GarageStatus to) async {
    final g = _garage!;
    final name = g.garage.name;
    final reinstate = to == GarageStatus.verified && g.status == GarageStatus.suspended;
    final note = await switch (to) {
      GarageStatus.verified => askForReason(
          context,
          title: reinstate ? 'Reinstate $name?' : 'Verify $name?',
          message: 'Customers will be able to find this garage and book its services.',
          confirmLabel: reinstate ? 'Reinstate' : 'Verify',
          askReason: false,
          destructive: false,
        ),
      GarageStatus.rejected => askForReason(
          context,
          title: 'Reject $name?',
          message: 'The owner will see your reason and can fix the profile to send it again.',
          confirmLabel: 'Reject',
        ),
      GarageStatus.suspended => askForReason(
          context,
          title: 'Suspend $name?',
          message: 'The garage will be hidden from customers and can\'t take new bookings. '
              'Existing bookings are not cancelled.',
          confirmLabel: 'Suspend',
        ),
      GarageStatus.pending => Future<String?>.value(),
    };
    if (note == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final updated = await context.read<AdminApi>().setGarageStatus(g.id, to, note: note);
      if (!mounted) return;
      setState(() => _garage = updated);
      context.read<AdminChanges>().changed();
      showSnack(context, switch (to) {
        GarageStatus.verified => reinstate ? 'Garage reinstated' : 'Garage verified',
        GarageStatus.rejected => 'Garage rejected',
        GarageStatus.suspended => 'Garage suspended',
        GarageStatus.pending => 'Saved',
      });
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _garage;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Garage review')),
      body: g == null
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load the garage', message: _error),
            )
          : RefreshIndicator(onRefresh: _load, child: _details(g)),
      bottomNavigationBar: g == null || g.nextStatuses.isEmpty ? null : _actions(g),
    );
  }

  Widget _details(AdminGarage a) {
    final g = a.garage;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(g.name, style: theme.textTheme.titleLarge)),
                  GarageStatusPill(g.status),
                ],
              ),
              if (g.description != null && g.description!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(g.description!, style: const TextStyle(color: AppColors.muted)),
              ],
              if (g.statusNote != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text('Reason: ${g.statusNote}'),
                ),
              ],
              const Divider(height: 24),
              _line(Icons.place_outlined, [if (g.area != null) g.area!, g.address].join(' · ')),
              _line(Icons.call_outlined, g.businessPhone),
              if (g.whatsappNumber != null) _line(Icons.chat_outlined, 'WhatsApp ${g.whatsappNumber}'),
              if (g.email != null) _line(Icons.mail_outline, g.email!),
              _line(Icons.schedule, g.openingHoursLabel == null ? 'Hours not set (09:00 – 18:00 used)' : 'Open ${g.openingHoursLabel}'),
              if (a.createdAt != null) _line(Icons.event_outlined, 'Registered ${formatDate(a.createdAt!)}'),
              if (a.verifiedAt != null && g.isVerified) _line(Icons.verified_outlined, 'Verified ${formatDate(a.verifiedAt!)}'),
              _line(Icons.event_note_outlined, '${a.bookingCount} booking${a.bookingCount == 1 ? '' : 's'} so far'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text('Owner', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(a.ownerName, style: const TextStyle(fontWeight: FontWeight.w600))),
                  if (!a.ownerActive) const StatusPill(label: 'Account deactivated', color: AppColors.error),
                ],
              ),
              const SizedBox(height: 6),
              _line(Icons.mail_outline, a.ownerEmail),
              if (a.ownerPhone != null) _line(Icons.phone_outlined, a.ownerPhone!),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text('Services (${g.services.length})', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: g.services.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No services added yet.', style: TextStyle(color: AppColors.muted)),
                )
              : Column(
                  children: [
                    for (final s in g.services)
                      ListTile(
                        title: Text(s.name),
                        subtitle: Text([
                          if (s.estimatedMinutes != null) '${s.estimatedMinutes} min',
                          if (!s.inCatalogue) 'Removed from catalogue' else if (!s.isAvailable) 'Hidden by garage',
                        ].join(' · ')),
                        trailing: Text('${formatBdt(s.startingPrice)}+', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 20),
        Text('History', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: a.history.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('  No changes yet.', style: TextStyle(color: AppColors.muted)),
                )
              : Column(
                  children: [for (final e in a.history) AuditEntryTile(entry: e, showTarget: false)],
                ),
        ),
      ],
    );
  }

  Widget _actions(AdminGarage g) {
    final buttons = <Widget>[];
    for (final s in g.nextStatuses) {
      final button = switch (s) {
        GarageStatus.verified => FilledButton.icon(
            key: const Key('admin-verify'),
            onPressed: _busy ? null : () => _change(s),
            icon: const Icon(Icons.verified_outlined),
            label: Text(g.status == GarageStatus.suspended ? 'Reinstate' : 'Verify'),
          ),
        GarageStatus.rejected => OutlinedButton.icon(
            key: const Key('admin-reject'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: _busy ? null : () => _change(s),
            icon: const Icon(Icons.close),
            label: const Text('Reject'),
          ),
        GarageStatus.suspended => OutlinedButton.icon(
            key: const Key('admin-suspend'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            onPressed: _busy ? null : () => _change(s),
            icon: const Icon(Icons.block),
            label: const Text('Suspend'),
          ),
        GarageStatus.pending => null,
      };
      if (button != null) buttons.add(Expanded(child: button));
    }
    return SafeArea(
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(
          children: [
            for (var i = 0; i < buttons.length; i++) ...[if (i > 0) const SizedBox(width: 12), buttons[i]],
          ],
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.muted),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      );
}
