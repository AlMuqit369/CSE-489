import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/inventory.dart';
import '../../models/maintenance.dart';
import '../../models/vehicle.dart';
import '../admin/admin_overview_section.dart';
import '../auth/verify_email_screen.dart';
import '../../state/auth_controller.dart';
import '../../state/bookings_controller.dart';
import '../../state/chat_controller.dart';
import '../../state/orders_controller.dart';
import '../../state/roadside_controller.dart';
import '../roadside/request_help_screen.dart';
import '../roadside/roadside_list_screen.dart';
import '../roadside/roadside_request_screen.dart';
import '../orders/orders_screen.dart';
import '../chat/chats_screen.dart';
import '../../state/inventory_controller.dart';
import '../bookings/bookings_screen.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';
import '../vehicles/maintenance_widgets.dart';
import '../vehicles/vehicle_details_screen.dart';
import '../vehicles/vehicles_screen.dart';
import '../../widgets/glass.dart';

/// Tabs the home screen can jump to.
enum HomeShortcut { garages, shop, bookings, vehicles, myGarage, inventory, adminGarages, adminServices }

/// Dashboard tab: greeting, account card and role-specific shortcuts.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onShortcut});

  /// Switches the bottom-navigation tab.
  final ValueChanged<HomeShortcut>? onShortcut;

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showGlassDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('You will need to sign in again to manage your account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await context.read<AuthController>().logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    if (user == null) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Row(
          children: [
            BrandBadge(size: 32),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'SMART VEHICLE',
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1),
              ),
            ),
          ],
        ),
        actions: [
          if (ChatController.canChat(user))
            Builder(builder: (context) {
              final unread = context.watch<ChatController>().unread;
              return IconButton(
                key: const Key('home-chats'),
                tooltip: unread == 0 ? 'Messages' : 'Messages ($unread unread)',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChatsScreen())),
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text('$unread'),
                  child: const Icon(Icons.forum_outlined),
                ),
              );
            }),
          IconButton(
            key: const Key('home-signout'),
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => _confirmSignOut(context),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottomInset(context)),
        children: [
          Text(
            '${_greeting()}, ${user.firstName}',
            key: const Key('home-greeting'),
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            switch (user.role) {
              UserRole.garageOwner => 'Manage your garage and services',
              UserRole.admin => 'Keep the platform safe and up to date',
              UserRole.mechanic => 'Your jobs at the garage',
              _ => 'Ready for a smoother ride?',
            },
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 20),
          if (!user.emailVerified) ...[
            AppCard(
              key: const Key('home-verify-email'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VerifyEmailScreen())),
              child: Row(
                children: [
                  const Icon(Icons.mark_email_unread_outlined, color: AppColors.pending),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Verify your email', style: TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          user.role == UserRole.garageOwner
                              ? 'Needed before you can open your shop.'
                              : 'Needed before you can order, book or ask for roadside help.',
                          style: const TextStyle(color: AppColors.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.muted),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          if (user.role == UserRole.customer) ...[
            _VehicleSnapshot(onOpenVehicles: () => onShortcut?.call(HomeShortcut.vehicles)),
            const SizedBox(height: 20),
            if (context.watch<BookingsController>().next case final next?) ...[
              Text('Next appointment', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              BookingCard(key: const Key('home-next-booking'), booking: next),
              const SizedBox(height: 20),
            ],
            Text('Quick actions', style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _ActionTile(
                    icon: Icons.search,
                    label: 'Find a garage',
                    onTap: () => onShortcut?.call(HomeShortcut.garages),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ActionTile(
                    icon: Icons.add_circle_outline,
                    label: 'Add vehicle',
                    onTap: () => VehiclesScreen.openForm(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final current = context.watch<RoadsideController>().current;
              return _ActionTile(
                key: const Key('home-roadside'),
                icon: current == null ? Icons.sos : current.problem.icon,
                color: AppColors.error,
                label: current == null
                    ? "Car broke down? Get roadside help"
                    : 'Roadside help: ${current.status.label.toLowerCase()}'
                        '${current.shop == null ? '' : ' · ${current.shop!.name}'}',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => current == null
                      ? const RequestHelpScreen()
                      : RoadsideRequestScreen(requestId: current.id, initial: current),
                )),
              );
            }),
            const SizedBox(height: 12),
            _ActionTile(
              key: const Key('home-shop'),
              icon: Icons.shopping_bag_outlined,
              label: 'Shop parts & accessories',
              onTap: () => onShortcut?.call(HomeShortcut.shop),
            ),
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final active = context.watch<OrdersController>().activeCount;
              return _ActionTile(
                key: const Key('home-orders'),
                icon: Icons.receipt_long_outlined,
                label: active == 0 ? 'My orders' : 'My orders · $active active',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OrdersScreen())),
              );
            }),
            const SizedBox(height: 20),
          ],
          if (user.role == UserRole.garageOwner) ...[
            Builder(builder: (context) {
              final requests = context.watch<BookingsController>().pending.length;
              return _ActionTile(
                icon: Icons.notifications_active_outlined,
                label: requests == 0
                    ? 'No new booking requests'
                    : '$requests new booking request${requests == 1 ? '' : 's'}',
                onTap: () => onShortcut?.call(HomeShortcut.bookings),
              );
            }),
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final roadside = context.watch<RoadsideController>();
              final open = roadside.openCount;
              final jobs = roadside.activeCount;
              return _ActionTile(
                key: const Key('home-roadside-requests'),
                icon: Icons.car_crash_outlined,
                color: open > 0 ? AppColors.error : null,
                label: [
                  open == 0 ? 'Roadside requests' : '$open roadside request${open == 1 ? '' : 's'} near you',
                  if (jobs > 0) '$jobs in progress',
                ].join(' · '),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoadsideListScreen())),
              );
            }),
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final fresh = context.watch<OrdersController>().newCount;
              return _ActionTile(
                key: const Key('home-shop-orders'),
                icon: Icons.shopping_bag_outlined,
                label: fresh == 0 ? 'Shop orders' : '$fresh new shop order${fresh == 1 ? '' : 's'} to confirm',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OrdersScreen())),
              );
            }),
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final unread = context.watch<ChatController>().unread;
              return _ActionTile(
                key: const Key('home-messages'),
                icon: Icons.forum_outlined,
                label: unread == 0
                    ? 'Customer messages'
                    : '$unread unread message${unread == 1 ? '' : 's'} from customers',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ChatsScreen())),
              );
            }),
            const SizedBox(height: 12),
            Builder(builder: (context) {
              final inventory = context.watch<InventoryController>();
              final s = inventory.summary;
              if (!inventory.hasLoaded || s.parts == 0) return const SizedBox.shrink();
              final low = s.needRestock;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ActionTile(
                  key: const Key('home-low-stock'),
                  icon: low == 0 ? Icons.inventory_2_outlined : Icons.warning_amber_rounded,
                  label: low == 0
                      ? 'Stock levels are fine'
                      : '$low part${low == 1 ? '' : 's'} need${low == 1 ? 's' : ''} restocking',
                  onTap: () {
                    if (low > 0) inventory.setFilter(PartFilter.low);
                    onShortcut?.call(HomeShortcut.inventory);
                  },
                ),
              );
            }),
            _ActionTile(
              icon: Icons.storefront_outlined,
              label: 'Open my garage',
              onTap: () => onShortcut?.call(HomeShortcut.myGarage),
            ),
            const SizedBox(height: 20),
          ],
          if (user.role == UserRole.mechanic)
            Builder(builder: (context) {
              final c = context.watch<BookingsController>();
              final fresh = c.newJobs.length;
              final working = c.workingJobs;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ActionTile(
                    key: const Key('home-new-jobs'),
                    icon: Icons.assignment_late_outlined,
                    label: fresh == 0 ? 'No new jobs' : '$fresh new job${fresh == 1 ? '' : 's'} to accept',
                    onTap: () => onShortcut?.call(HomeShortcut.bookings),
                  ),
                  const SizedBox(height: 20),
                  if (working.isNotEmpty) ...[
                    Text('Working on', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 10),
                    for (final b in working.take(3)) ...[
                      BookingCard(booking: b, showCustomer: true),
                      const SizedBox(height: 12),
                    ],
                    const SizedBox(height: 8),
                  ],
                ],
              );
            }),
          if (user.role == UserRole.admin)
            AdminOverviewSection(
              onOpenGarages: () => onShortcut?.call(HomeShortcut.adminGarages),
              onOpenServices: () => onShortcut?.call(HomeShortcut.adminServices),
            ),
          Text('Account', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: AppColors.sage,
                      child: Text(
                        user.firstName.isNotEmpty ? user.firstName[0].toUpperCase() : '?',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(user.fullName, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 4),
                          StatusPill(label: user.role.label, color: AppColors.primary),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 28),
                _InfoRow(icon: Icons.mail_outline, label: 'Email', value: user.email),
                if (user.phone != null && user.phone!.isNotEmpty)
                  _InfoRow(icon: Icons.phone_outlined, label: 'Phone', value: user.phone!),
                if (user.createdAt != null)
                  _InfoRow(
                    icon: Icons.calendar_today_outlined,
                    label: 'Member since',
                    value: MaterialLocalizations.of(context).formatMediumDate(user.createdAt!.toLocal()),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Customer's first vehicle, like the "MY VEHICLE" card in the mockup.
class _VehicleSnapshot extends StatelessWidget {
  const _VehicleSnapshot({required this.onOpenVehicles});

  final VoidCallback onOpenVehicles;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VehiclesController>();
    final Vehicle? vehicle = controller.vehicles.isEmpty ? null : controller.vehicles.first;

    return Container(
      key: const Key('home-vehicle-card'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        border: Border.all(color: AppColors.heroBorder),
        borderRadius: BorderRadius.circular(24),
      ),
      child: vehicle == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('MY VEHICLE', style: TextStyle(color: Colors.white70, letterSpacing: 1)),
                const SizedBox(height: 8),
                Text(
                  controller.isLoading && !controller.hasLoaded ? 'Loading…' : 'No vehicle added yet',
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  onPressed: () => VehiclesScreen.openForm(context),
                  child: const Text('Add your first vehicle'),
                ),
              ],
            )
          : InkWell(
              onTap: () => VehicleDetailsScreen.open(context, vehicle.id),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('MY VEHICLE', style: TextStyle(color: Colors.white70, letterSpacing: 1)),
                        const SizedBox(height: 6),
                        Text(
                          vehicle.displayName,
                          style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${vehicle.subtitle}  ·  ${vehicle.registrationNumber}',
                          style: const TextStyle(color: Colors.white70),
                        ),
                        if (vehicle.mileageKm != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            formatKm(vehicle.mileageKm!),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                          ),
                        ],
                        if (vehicle.nextReminder case final next?) ...[
                          const SizedBox(height: 8),
                          Row(
                            key: const Key('home-next-reminder'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                next.urgency?.icon ?? Icons.notifications_none,
                                size: 16,
                                color: next.urgency == ReminderUrgency.planned ? Colors.white70 : AppColors.accent,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${next.title} · ${reminderDueText(next)}',
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (controller.vehicles.length > 1)
                          GestureDetector(
                            onTap: onOpenVehicles,
                            child: Text(
                              '+${controller.vehicles.length - 1} more',
                              style: const TextStyle(color: Colors.white70, decoration: TextDecoration.underline),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(vehicle.type.icon, color: Colors.white, size: 48),
                ],
              ),
            ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({super.key, required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final Color? color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: color ?? AppColors.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          const Icon(Icons.chevron_right, color: AppColors.muted),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.muted),
          const SizedBox(width: 12),
          SizedBox(
            width: 104,
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}
