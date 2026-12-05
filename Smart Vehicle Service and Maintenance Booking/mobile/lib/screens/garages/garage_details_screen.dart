import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../bookings/book_service_screen.dart';

/// Public garage profile: contact details, hours and the service menu.
class GarageDetailsScreen extends StatefulWidget {
  const GarageDetailsScreen({super.key, required this.garageId, this.initial});

  final int garageId;

  /// Shown immediately while the full details load.
  final Garage? initial;

  @override
  State<GarageDetailsScreen> createState() => _GarageDetailsScreenState();
}

class _GarageDetailsScreenState extends State<GarageDetailsScreen> {
  late Garage? _garage = widget.initial;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final g = await context.read<GarageApi>().details(widget.garageId);
      if (mounted) setState(() => _garage = g);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    showSnack(context, '$label copied: $value');
  }

  @override
  Widget build(BuildContext context) {
    final g = _garage;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Garage details')),
      body: g == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : EmptyState(icon: Icons.error_outline, title: 'Could not load garage', message: _error),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  _header(context, g),
                  const SizedBox(height: 16),
                  _contact(g),
                  const SizedBox(height: 24),
                  Text('Services', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (g.services.isEmpty)
                    const AppCard(
                      child: Text(
                        'This garage has not listed any services yet.',
                        style: TextStyle(color: AppColors.muted),
                      ),
                    )
                  else
                    for (final s in g.services) ...[
                      _ServiceTile(service: s, onTap: () => _book(g, s.serviceId)),
                      const SizedBox(height: 8),
                    ],
                ],
              ),
            ),
      bottomNavigationBar: g == null || g.services.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton.icon(
                key: const Key('garage-book'),
                onPressed: () => _book(g, null),
                icon: const Icon(Icons.event_available),
                label: const Text('Book a service'),
              ),
            ),
    );
  }

  void _book(Garage g, int? serviceId) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BookServiceScreen(garage: g, initialServiceId: serviceId),
    ));
  }

  Widget _header(BuildContext context, Garage g) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            g.name,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Icon(
                g.isVerified ? Icons.verified : Icons.hourglass_top,
                color: g.isVerified ? Colors.white : AppColors.accent,
                size: 16,
              ),
              Text(
                g.isVerified ? 'Verified garage' : g.status.label,
                style: const TextStyle(color: Colors.white70),
              ),
              if (g.area != null) Text('·  ${g.area}', style: const TextStyle(color: Colors.white70)),
            ],
          ),
          if (g.description != null && g.description!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(g.description!, style: const TextStyle(color: Colors.white)),
          ],
        ],
      ),
    );
  }

  Widget _contact(Garage g) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.place_outlined, color: AppColors.primary),
            title: Text(g.address),
            subtitle: g.area == null ? null : Text(g.area!),
          ),
          if (g.openingHoursLabel != null)
            ListTile(
              leading: const Icon(Icons.schedule, color: AppColors.primary),
              title: Text('Open ${g.openingHoursLabel}'),
            ),
          ListTile(
            leading: const Icon(Icons.call_outlined, color: AppColors.primary),
            title: Text(g.businessPhone),
            subtitle: const Text('Business phone'),
            trailing: IconButton(
              tooltip: 'Copy number',
              icon: const Icon(Icons.copy, size: 20),
              onPressed: () => _copy('Phone', g.businessPhone),
            ),
          ),
          if (g.whatsappNumber != null)
            ListTile(
              leading: const Icon(Icons.chat_outlined, color: AppColors.primary),
              title: Text(g.whatsappNumber!),
              subtitle: const Text('WhatsApp'),
              trailing: IconButton(
                tooltip: 'Copy WhatsApp number',
                icon: const Icon(Icons.copy, size: 20),
                onPressed: () => _copy('WhatsApp', g.whatsappNumber!),
              ),
            ),
          if (g.email != null)
            ListTile(
              leading: const Icon(Icons.mail_outline, color: AppColors.primary),
              title: Text(g.email!),
              subtitle: const Text('Email'),
            ),
        ],
      ),
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({required this.service, this.onTap});

  final OfferedService service;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          const Icon(Icons.build_outlined, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(service.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (service.estimatedMinutes != null)
                  Text(
                    'About ${service.estimatedMinutes} min',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          Text(
            '${formatBdt(service.startingPrice)}+',
            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryDark),
          ),
        ],
      ),
    );
  }
}
