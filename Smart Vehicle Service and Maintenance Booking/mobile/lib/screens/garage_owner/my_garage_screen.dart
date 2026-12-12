import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../state/bookings_controller.dart';
import '../../state/inventory_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../orders/order_widgets.dart';
import 'delivery_settings_screen.dart';
import 'garage_profile_form_screen.dart';
import 'garage_services_screen.dart';
import 'roadside_settings_screen.dart';
import '../reviews/garage_reviews_screen.dart';
import '../reviews/review_widgets.dart';
import 'mechanics_screen.dart';

/// Garage owner tab: set up the garage profile, its service menu and
/// mechanics, read and answer customer reviews, and open or switch branches.
/// Bookings, Inventory and this tab all work on the branch picked here.
class MyGarageScreen extends StatefulWidget {
  const MyGarageScreen({super.key});

  @override
  State<MyGarageScreen> createState() => _MyGarageScreenState();
}

class _MyGarageScreenState extends State<MyGarageScreen> {
  Garage? _garage;
  List<Garage> _branches = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<GarageApi>();
      final g = await api.myGarage();
      final branches = g == null ? const <Garage>[] : await api.branches();
      if (mounted) {
        setState(() {
          _garage = g;
          _branches = branches;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editProfile() async {
    final saved = await Navigator.of(context).push<Garage>(
      MaterialPageRoute(builder: (_) => GarageProfileFormScreen(garage: _garage)),
    );
    if (saved != null && mounted) {
      final created = _garage == null;
      setState(() => _garage = saved);
      showSnack(context, created ? 'Garage created. Now add your services.' : 'Profile saved');
    }
  }

  Future<void> _openBranch() async {
    final opened = await Navigator.of(context).push<Garage>(
      MaterialPageRoute(builder: (_) => GarageProfileFormScreen(garage: _garage, newBranch: true)),
    );
    if (opened == null || !mounted) return;
    await _switchTo(opened);
    if (mounted) showSnack(context, '${opened.name} sent for approval. Add its services meanwhile.');
  }

  /// Works on [branch] from now on, here and in the Bookings and Inventory tabs.
  Future<void> _switchTo(Garage branch) async {
    context.read<GarageApi>().useBranch(branch.id);
    final bookings = context.read<BookingsController>();
    final inventory = context.read<InventoryController>();
    await _load();
    bookings.load();
    if (inventory.hasLoaded) inventory.refresh();
  }

  Future<void> _chooseBranch() async {
    final current = _garage;
    final picked = await showModalBottomSheet<Garage>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Your branches', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            for (final b in _branches)
              ListTile(
                key: Key('branch-${b.id}'),
                leading: Icon(b.id == current?.id ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: AppColors.primary),
                title: Text(b.name),
                subtitle: Text([if (b.area != null) b.area!, b.status.label].join(' · ')),
                onTap: () => Navigator.pop(ctx, b),
              ),
          ],
        ),
      ),
    );
    if (picked != null && picked.id != current?.id && mounted) {
      await _switchTo(picked);
      if (mounted) showSnack(context, 'Now working on ${picked.name}');
    }
  }

  Future<void> _editServices() async {
    final saved = await Navigator.of(context).push<Garage>(
      MaterialPageRoute(builder: (_) => GarageServicesScreen(current: _garage!.services)),
    );
    if (saved != null && mounted) {
      setState(() => _garage = saved);
      showSnack(context, 'Services saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _garage;
    Widget body;
    if (_loading && g == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && g == null) {
      body = ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load your garage', message: _error),
        Center(child: TextButton(onPressed: _load, child: const Text('Try again'))),
      ]);
    } else if (g == null) {
      body = ListView(children: [
        EmptyState(
          icon: Icons.storefront_outlined,
          title: 'Set up your garage',
          message: 'Add your garage details so customers can find you and see your services.',
          actionLabel: 'Create garage profile',
          onAction: _editProfile,
        ),
      ]);
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          if (_branches.length > 1) ...[
            AppCard(
              key: const Key('garage-branch-switch'),
              onTap: _chooseBranch,
              child: Row(
                children: [
                  const Icon(Icons.store_mall_directory_outlined, color: AppColors.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Branch ${_branches.indexWhere((b) => b.id == g.id) + 1} of ${_branches.length}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const Text('Switch', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600)),
                  const Icon(Icons.unfold_more, color: AppColors.primary),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(g.name, style: Theme.of(context).textTheme.titleLarge),
                    ),
                    g.isVerified
                        ? const StatusPill(label: 'Verified', color: AppColors.primary, icon: Icons.verified)
                        : StatusPill(label: g.status.label, color: AppColors.accent),
                  ],
                ),
                const SizedBox(height: 8),
                _line(Icons.place_outlined, [if (g.area != null) g.area!, g.address].join(' · ')),
                g.location == null
                    ? _line(Icons.wrong_location_outlined, 'Not on the map yet: customers can\'t see how far you are')
                    : _line(Icons.pin_drop_outlined, 'On the map at ${g.location!.label}'),
                _line(Icons.call_outlined, g.businessPhone),
                if (g.whatsappNumber != null) _line(Icons.chat_outlined, 'WhatsApp ${g.whatsappNumber}'),
                if (g.email != null) _line(Icons.mail_outline, g.email!),
                if (g.openingHoursLabel != null) _line(Icons.schedule, 'Open ${g.openingHoursLabel}'),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const Key('garage-edit-profile'),
                    onPressed: _editProfile,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit profile'),
                  ),
                ),
              ],
            ),
          ),
          if (!g.isVerified) ...[
            const SizedBox(height: 12),
            Container(
              key: const Key('garage-status-notice'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: (g.status == GarageStatus.pending ? AppColors.accent : AppColors.error)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(_statusNotice(g)),
            ),
          ],
          const SizedBox(height: 12),
          AppCard(
            key: const Key('garage-mechanics'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MechanicsScreen())),
            child: const Row(
              children: [
                Icon(Icons.engineering_outlined, color: AppColors.primary),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Mechanics', style: TextStyle(fontWeight: FontWeight.w600)),
                      Text('Add staff and give them jobs', style: TextStyle(color: AppColors.muted)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            key: const Key('garage-reviews'),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => GarageReviewsScreen(garageId: g.id, garageName: g.name, canReply: true),
              ));
              if (mounted) _load(); // replies don't change the average, but new reviews may have come in
            },
            child: Row(
              children: [
                const Icon(Icons.reviews_outlined, color: AppColors.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Customer reviews', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      RatingBadge(average: g.averageRating, count: g.reviewCount),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            key: const Key('garage-roadside'),
            onTap: () async {
              final saved = await Navigator.of(context).push<Garage>(MaterialPageRoute(
                builder: (_) => RoadsideSettingsScreen(garage: g),
              ));
              if (saved != null && mounted) _load();
            },
            child: Row(
              children: [
                const Icon(Icons.car_crash_outlined, color: AppColors.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Roadside help', style: TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        g.roadside.offered
                            ? 'Up to ${g.roadside.radiusKm.toStringAsFixed(g.roadside.radiusKm % 1 == 0 ? 0 : 1)} km · call-out ${formatBdt(g.roadside.fee)}'
                            : 'Off: turn on to go out to breakdowns',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            key: const Key('garage-delivery'),
            onTap: () async {
              final saved = await Navigator.of(context).push<Garage>(MaterialPageRoute(
                builder: (_) => DeliverySettingsScreen(garage: g),
              ));
              if (saved != null && mounted) _load();
            },
            child: Row(
              children: [
                const Icon(Icons.local_shipping_outlined, color: AppColors.primary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Home delivery', style: TextStyle(fontWeight: FontWeight.w600)),
                      Text(deliveryLabel(g.delivery), style: const TextStyle(color: AppColors.muted)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            key: const Key('garage-open-branch'),
            onTap: _openBranch,
            child: const Row(
              children: [
                Icon(Icons.add_business_outlined, color: AppColors.primary),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Open a new branch', style: TextStyle(fontWeight: FontWeight.w600)),
                      Text('Another location; an admin approves it', style: TextStyle(color: AppColors.muted)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(child: Text('Services & prices', style: Theme.of(context).textTheme.titleMedium)),
              TextButton.icon(
                key: const Key('garage-manage-services'),
                onPressed: _editServices,
                icon: const Icon(Icons.tune),
                label: Text(g.services.isEmpty ? 'Add services' : 'Manage'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (g.services.isEmpty)
            const AppCard(
              child: Text(
                'No services yet. Add the services you offer and their starting prices.',
                style: TextStyle(color: AppColors.muted),
              ),
            )
          else
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final s in g.services)
                    ListTile(
                      title: Text(s.name),
                      subtitle: Text([
                        if (s.estimatedMinutes != null) '${s.estimatedMinutes} min',
                        if (!s.inCatalogue)
                          'Removed from the catalogue by an admin'
                        else if (!s.isAvailable)
                          'Hidden from customers',
                      ].join(' · ')),
                      trailing: Text(
                        '${formatBdt(s.startingPrice)}+',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('My garage')),
      body: RefreshIndicator(onRefresh: _load, child: body),
    );
  }

  /// Explains to the owner what their verification status means.
  String _statusNotice(Garage g) {
    final reason = g.statusNote == null ? '' : '\nReason: ${g.statusNote}';
    return switch (g.status) {
      GarageStatus.pending =>
        "Customers can't find or book your garage until an admin verifies it. Add your services meanwhile.",
      GarageStatus.rejected =>
        'An admin rejected your garage.$reason\nFix your profile and save it to send it for review again.',
      GarageStatus.suspended =>
        'Your garage is suspended and hidden from customers.$reason\nContact support to have it reinstated.',
      GarageStatus.verified => '',
    };
  }

  Widget _line(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.muted),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      );
}
