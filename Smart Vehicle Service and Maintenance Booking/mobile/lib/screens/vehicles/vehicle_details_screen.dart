import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance.dart';
import '../../models/vehicle.dart';
import '../../services/api_client.dart';
import '../../services/vehicle_api.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'maintenance_widgets.dart';
import 'reminder_form_screen.dart';
import 'service_history_screen.dart';
import 'service_record_form_screen.dart';
import 'vehicles_screen.dart';

/// One vehicle: mileage, maintenance reminders and recent service history.
class VehicleDetailsScreen extends StatefulWidget {
  const VehicleDetailsScreen({super.key, required this.vehicleId});

  final int vehicleId;

  static Future<void> open(BuildContext context, int vehicleId) => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => VehicleDetailsScreen(vehicleId: vehicleId)),
  );

  /// Opens the reminder form; returns true if a reminder was saved.
  static Future<bool> openReminderForm(
    BuildContext context,
    Vehicle vehicle, {
    Reminder? reminder,
    String? initialTitle,
    DateTime? initialDueDate,
  }) async {
    final saved = await Navigator.of(context).push<Reminder>(
      MaterialPageRoute(
        builder: (_) => ReminderFormScreen(
          vehicle: vehicle,
          reminder: reminder,
          initialTitle: initialTitle,
          initialDueDate: initialDueDate,
        ),
      ),
    );
    if (saved == null || !context.mounted) return false;
    showSnack(context, reminder == null ? 'Reminder added' : 'Reminder saved');
    await context.read<VehiclesController>().refresh();
    return true;
  }

  @override
  State<VehicleDetailsScreen> createState() => _VehicleDetailsScreenState();
}

class _VehicleDetailsScreenState extends State<VehicleDetailsScreen> {
  static const _recentCount = 3;

  ReminderList? _reminders;
  List<ServiceRecord>? _history;
  String? _error;
  bool _busy = false;

  VehicleApi get _api => context.read<VehicleApi>();
  int get _id => widget.vehicleId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final (reminders, history) = await (_api.reminders(_id), _api.history(_id)).wait;
      if (!mounted) return;
      setState(() {
        _reminders = reminders;
        _history = history;
      });
    } on ParallelWaitError catch (e) {
      final err = (e.errors.$1 ?? e.errors.$2)?.error;
      if (mounted) setState(() => _error = err is ApiException ? err.message : 'Could not load the details.');
    }
  }

  /// Runs [work], then reloads this screen and the vehicle summaries.
  Future<void> _change(Future<void> Function() work, {String? done}) async {
    setState(() => _busy = true);
    try {
      await work();
      if (!mounted) return;
      if (done != null) showSnack(context, done);
      await Future.wait([_load(), context.read<VehiclesController>().refresh()]);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.fieldErrors.values.firstOrNull ?? e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateMileage(Vehicle v) async {
    final km = await askMileage(context, v);
    if (km == null || !mounted) return;
    await _change(() async {
      final updated = await _api.updateMileage(v.id, km);
      if (mounted) context.read<VehiclesController>().replace(updated);
    }, done: 'Mileage updated');
  }

  Future<void> _markDone(Vehicle v, Reminder r) async {
    final answer = await askReminderDone(context, r, v);
    if (answer == null || !mounted) return;
    ReminderDone? result;
    await _change(() async {
      result = await _api.completeReminder(v.id, r.id, odometerKm: answer.odometerKm, addToHistory: answer.addToHistory);
    });
    final next = result?.next;
    if (result != null && mounted) {
      showSnack(context, next == null ? '${r.title} done' : '${r.title} done. Next: ${reminderDueText(next)}');
    }
  }

  Future<void> _deleteReminder(Vehicle v, Reminder r) async {
    final ok = await confirmDelete(context, title: 'Delete reminder?', message: '${r.title} will be removed.');
    if (!ok || !mounted) return;
    await _change(() => _api.deleteReminder(v.id, r.id), done: 'Reminder deleted');
  }

  Future<void> _editReminder(Vehicle v, [Reminder? r]) async {
    if (await VehicleDetailsScreen.openReminderForm(context, v, reminder: r)) await _load();
  }

  Future<void> _openRecord(Vehicle v, [ServiceRecord? r]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ServiceRecordFormScreen(vehicle: v, record: r)),
    );
    if (changed == true && mounted) {
      showSnack(context, r == null ? 'Service added to the history' : 'History updated');
      await _load();
    }
  }

  Future<void> _openHistory(Vehicle v) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ServiceHistoryScreen(vehicle: v)));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = context.watch<VehiclesController>().vehicles.where((v) => v.id == _id).firstOrNull;
    if (vehicle == null) {
      return Scaffold(
        appBar: AppBar(backgroundColor: AppColors.mint),
        body: const EmptyState(icon: Icons.directions_car_outlined, title: 'This vehicle was removed'),
      );
    }
    final reminders = _reminders;
    final history = _history;

    Widget content;
    if (_error != null && reminders == null) {
      content = Column(
        children: [
          EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load the details', message: _error),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ],
      );
    } else if (reminders == null || history == null) {
      content = const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Reminders',
            action: TextButton.icon(
              key: const Key('reminder-add'),
              onPressed: _busy ? null : () => _editReminder(vehicle),
              icon: const Icon(Icons.add_alert_outlined),
              label: const Text('Add'),
            ),
          ),
          if (reminders.active.isEmpty)
            const _Hint('No reminders yet. Add one for oil changes, renewals and other regular jobs.')
          else
            for (final r in reminders.active)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ReminderTile(
                  reminder: r,
                  onDone: _busy ? null : () => _markDone(vehicle, r),
                  onEdit: _busy ? null : () => _editReminder(vehicle, r),
                  onDelete: _busy ? null : () => _deleteReminder(vehicle, r),
                ),
              ),
          if (reminders.completed.isNotEmpty)
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const Key('reminders-done'),
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Done recently (${reminders.completed.length})',
                  style: const TextStyle(color: AppColors.muted, fontSize: 14),
                ),
                children: [
                  for (final r in reminders.completed)
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: ReminderTile(reminder: r)),
                ],
              ),
            ),
          SectionHeader(
            'Service history',
            action: TextButton.icon(
              key: const Key('history-add'),
              onPressed: _busy ? null : () => _openRecord(vehicle),
              icon: const Icon(Icons.post_add),
              label: const Text('Log'),
            ),
          ),
          if (history.isEmpty)
            const _Hint('No services yet. Bookings you complete in the app appear here, or log one yourself.')
          else ...[
            for (final r in history.take(_recentCount))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ServiceRecordTile(record: r, onTap: r.fromBooking ? null : () => _openRecord(vehicle, r)),
              ),
            if (history.length > _recentCount)
              TextButton(
                key: const Key('history-view-all'),
                onPressed: () => _openHistory(vehicle),
                child: Text('View all ${history.length} services'),
              ),
          ],
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text(vehicle.displayName),
        actions: [
          IconButton(
            key: const Key('vehicle-edit'),
            tooltip: 'Edit vehicle',
            onPressed: () => VehiclesScreen.openForm(context, vehicle: vehicle),
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: [
            _Header(vehicle: vehicle, onUpdateMileage: _busy ? null : () => _updateMileage(vehicle)),
            content,
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: const TextStyle(color: AppColors.muted)),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.vehicle, required this.onUpdateMileage});

  final Vehicle vehicle;
  final VoidCallback? onUpdateMileage;

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      v.registrationNumber,
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    Text(v.subtitle, style: const TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
              Icon(v.type.icon, color: Colors.white, size: 40),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.speed, color: Colors.white70, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  v.mileageKm == null ? 'Mileage not set' : formatKm(v.mileageKm!),
                  key: const Key('vehicle-mileage-text'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16),
                ),
              ),
              OutlinedButton(
                key: const Key('vehicle-update-mileage'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onUpdateMileage,
                child: const Text('Update'),
              ),
            ],
          ),
          if (v.lastServiceDate != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Last service ${shortDate(v.lastServiceDate!)}',
                style: const TextStyle(color: Colors.white70),
              ),
            ),
        ],
      ),
    );
  }
}
