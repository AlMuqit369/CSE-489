import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'garage_profile_form_screen.dart';
import 'garage_services_screen.dart';
import '../reviews/garage_reviews_screen.dart';
import '../reviews/review_widgets.dart';
import 'mechanics_screen.dart';

/// Garage owner tab: set up the garage profile, its service menu and
/// mechanics, and read and answer customer reviews.
class MyGarageScreen extends StatefulWidget {
  const MyGarageScreen({super.key});

  @override
  State<MyGarageScreen> createState() => _MyGarageScreenState();
}

class _MyGarageScreenState extends State<MyGarageScreen> {
  Garage? _garage;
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
      final g = await context.read<GarageApi>().myGarage();
      if (mounted) setState(() => _garage = g);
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
