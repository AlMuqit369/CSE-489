import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/geo.dart';
import '../../models/roadside.dart';
import '../../services/api_client.dart';
import '../../services/roadside_api.dart';
import '../../state/auth_controller.dart';
import '../../state/roadside_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../orders/order_widgets.dart' show formatWhen;
import 'request_help_screen.dart';
import 'roadside_request_screen.dart';

/// Roadside requests. Customers: the one in progress and past ones, with a
/// button to ask for help. Shop owners: requests near their branches to
/// accept, jobs they are on, and finished jobs.
class RoadsideListScreen extends StatefulWidget {
  const RoadsideListScreen({super.key});

  @override
  State<RoadsideListScreen> createState() => _RoadsideListScreenState();
}

class _RoadsideListScreenState extends State<RoadsideListScreen> {
  List<RoadsideRequest>? _done;
  String? _doneError;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final controller = context.read<RoadsideController>();
    final api = context.read<RoadsideApi>();
    controller.load(quiet: controller.hasLoaded);
    try {
      final list = await api.list(done: true);
      if (mounted) setState(() => _done = list.requests);
    } on ApiException catch (e) {
      if (mounted) setState(() => _doneError = e.message);
    }
  }

  Future<void> _open(RoadsideRequest r) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RoadsideRequestScreen(requestId: r.id, initial: r),
    ));
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.read<AuthController>().user?.role == UserRole.garageOwner;
    final controller = context.watch<RoadsideController>();
    final active = controller.requests;
    final open = active.where((r) => r.status == RoadsideStatus.open && shop).toList();
    final mine = active.where((r) => !(r.status == RoadsideStatus.open && shop)).toList();
    final done = _done;
    final current = controller.current;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: Text(shop ? 'Roadside requests' : 'Roadside help')),
      floatingActionButton: !shop && controller.hasLoaded && current == null
          ? FloatingActionButton.extended(
              key: const Key('roadside-ask'),
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RequestHelpScreen()));
                if (mounted) _refresh();
              },
              icon: const Icon(Icons.sos),
              label: const Text('Ask for help'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
          children: [
            if (controller.error != null && !controller.hasLoaded)
              EmptyState(icon: Icons.cloud_off, title: 'Could not load', message: controller.error)
            else if (!controller.hasLoaded)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else ...[
              if (shop) ...[
                _heading('Near you, waiting for a shop'),
                if (open.isEmpty)
                  const _Hint('No open requests near your branches right now. New ones show up here and on Home.')
                else
                  for (final r in open) _RequestTile(request: r, shop: true, onTap: () => _open(r)),
                const SizedBox(height: 12),
                _heading('Your jobs'),
                if (mine.isEmpty)
                  const _Hint('Jobs you accept show here until they are done.')
                else
                  for (final r in mine) _RequestTile(request: r, shop: true, onTap: () => _open(r)),
              ] else ...[
                if (mine.isEmpty)
                  const _Hint(
                    "If your car breaks down and can't reach a shop, ask for help: nearby shops that go out to "
                    'breakdowns get your location, and the first to accept comes to you.',
                  )
                else ...[
                  _heading('In progress'),
                  for (final r in mine) _RequestTile(request: r, shop: false, onTap: () => _open(r)),
                ],
              ],
              const SizedBox(height: 12),
              _heading(shop ? 'Finished jobs' : 'Past requests'),
              if (done == null)
                _doneError == null ? const LinearProgressIndicator() : _Hint(_doneError!)
              else if (done.isEmpty)
                const _Hint('Nothing yet.')
              else
                for (final r in done) _RequestTile(request: r, shop: shop, onTap: () => _open(r)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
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

class _RequestTile extends StatelessWidget {
  const _RequestTile({required this.request, required this.shop, required this.onTap});

  final RoadsideRequest request;
  final bool shop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final nearest = r.branches.firstOrNull;
    final sub = [
      r.code,
      if (shop && r.status == RoadsideStatus.open && nearest != null) '${formatDistance(nearest.distanceKm)} from ${nearest.name}',
      if (shop && r.status != RoadsideStatus.open) r.customerName,
      if (!shop && r.shop != null) r.shop!.name,
      if (r.createdAt != null) formatWhen(r.createdAt!),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        key: Key('roadside-${r.id}'),
        onTap: onTap,
        child: Row(
          children: [
            Icon(r.problem.icon, color: r.status.isActive ? AppColors.error : AppColors.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.problem.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(sub, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  if ((r.locationNote ?? '').isNotEmpty)
                    Text(r.locationNote!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusPill(
              // A finished job still waiting for the money stands out.
              label: r.actions.canPay || r.actions.canMarkCash ? 'To pay' : r.status.label,
              color: r.actions.canPay || r.actions.canMarkCash ? AppColors.accent : switch (r.status) {
                RoadsideStatus.open => AppColors.accent,
                RoadsideStatus.cancelled => AppColors.error,
                RoadsideStatus.completed => AppColors.muted,
                _ => AppColors.primary,
              },
            ),
          ],
        ),
      ),
    );
  }
}
