import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/vehicle.dart';
import '../../services/api_client.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'maintenance_widgets.dart';
import 'vehicle_details_screen.dart';
import 'vehicle_form_screen.dart';
import '../../widgets/glass.dart';

/// "My vehicles" tab: list, add, edit and delete the customer's vehicles.
class VehiclesScreen extends StatelessWidget {
  const VehiclesScreen({super.key});

  static Future<void> openForm(BuildContext context, {Vehicle? vehicle}) async {
    final saved = await Navigator.of(context).push<Vehicle>(
      MaterialPageRoute(builder: (_) => VehicleFormScreen(vehicle: vehicle)),
    );
    if (saved != null && context.mounted) {
      showSnack(context, vehicle == null ? '${saved.displayName} added' : 'Changes saved');
    }
  }

  Future<void> _confirmDelete(BuildContext context, Vehicle vehicle) async {
    final ok = await showGlassDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove vehicle?'),
        content: Text('${vehicle.displayName} (${vehicle.registrationNumber}) will be removed from your account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await context.read<VehiclesController>().remove(vehicle.id);
      if (context.mounted) showSnack(context, '${vehicle.displayName} removed');
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VehiclesController>();
    final vehicles = controller.vehicles;

    Widget body;
    if (!controller.hasLoaded && controller.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (!controller.hasLoaded && controller.error != null) {
      body = ListView(children: [
        EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load your vehicles',
          message: controller.error,
        ),
        Center(child: TextButton(onPressed: controller.load, child: const Text('Try again'))),
      ]);
    } else if (vehicles.isEmpty) {
      body = ListView(children: [
        EmptyState(
          icon: Icons.directions_car_outlined,
          title: 'No vehicles yet',
          message: 'Add your car or bike to book services and keep its maintenance history.',
          actionLabel: 'Add vehicle',
          onAction: () => openForm(context),
        ),
      ]);
    } else {
      body = ListView.separated(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 100 + bottomInset(context)),
        itemCount: vehicles.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) => _VehicleCard(
          vehicle: vehicles[i],
          onOpen: () => VehicleDetailsScreen.open(context, vehicles[i].id),
          onEdit: () => openForm(context, vehicle: vehicles[i]),
          onDelete: () => _confirmDelete(context, vehicles[i]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('My vehicles'),
      ),
      body: RefreshIndicator(onRefresh: controller.load, child: body),
      floatingActionButton: vehicles.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const Key('vehicles-add'),
              onPressed: () => openForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Add vehicle'),
            ),
    );
  }
}

class _VehicleCard extends StatelessWidget {
  const _VehicleCard({required this.vehicle, required this.onOpen, required this.onEdit, required this.onDelete});

  final Vehicle vehicle;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final next = vehicle.nextReminder;
    return AppCard(
      key: Key('vehicle-card-${vehicle.id}'),
      onTap: onOpen,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.sage,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(vehicle.type.icon, color: AppColors.primary, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(vehicle.displayName, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(vehicle.subtitle, style: const TextStyle(color: AppColors.muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    StatusPill(label: vehicle.registrationNumber, color: AppColors.primaryDark),
                    if (vehicle.mileageKm != null)
                      StatusPill(
                        label: formatKm(vehicle.mileageKm!),
                        color: AppColors.primary,
                        icon: Icons.speed,
                      ),
                    if (vehicle.dueReminders > 0)
                      StatusPill(
                        key: Key('vehicle-due-${vehicle.id}'),
                        label: vehicle.dueReminders == 1 ? '1 due' : '${vehicle.dueReminders} due',
                        color: AppColors.error,
                        icon: Icons.notifications_active_outlined,
                      ),
                  ],
                ),
                if (next != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Next: ${next.title} · ${reminderDueText(next)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: next.urgency?.color ?? AppColors.muted),
                  ),
                ],
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Vehicle options',
            onSelected: (v) => switch (v) {
              'open' => onOpen(),
              'edit' => onEdit(),
              _ => onDelete(),
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'open', child: Text('History & reminders')),
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Remove')),
            ],
          ),
        ],
      ),
    );
  }
}
