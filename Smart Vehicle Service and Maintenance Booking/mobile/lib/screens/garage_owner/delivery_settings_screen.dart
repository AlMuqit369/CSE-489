import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../models/order.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Garage owner: whether this branch delivers shop orders, the fee and how
/// far it goes. Saved straight away; no admin approval needed.
class DeliverySettingsScreen extends StatefulWidget {
  const DeliverySettingsScreen({super.key, required this.garage});

  final Garage garage;

  @override
  State<DeliverySettingsScreen> createState() => _DeliverySettingsScreenState();
}

class _DeliverySettingsScreenState extends State<DeliverySettingsScreen> {
  final _form = GlobalKey<FormState>();
  late bool _offered = widget.garage.delivery.offered;
  late final _fee = TextEditingController(text: _plain(widget.garage.delivery.fee));
  late final _radius = TextEditingController(text: widget.garage.delivery.radiusKm == null ? '' : _plain(widget.garage.delivery.radiusKm!));
  bool _saving = false;
  Map<String, String> _errors = const {};

  static String _plain(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _fee.dispose();
    _radius.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _errors = const {});
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final g = await context.read<GarageApi>().saveDelivery(DeliveryTerms(
        offered: _offered,
        fee: double.tryParse(_fee.text.trim()) ?? 0,
        radiusKm: _radius.text.trim().isEmpty ? null : double.tryParse(_radius.text.trim()),
      ));
      if (!mounted) return;
      showSnack(context, 'Delivery settings saved.');
      Navigator.of(context).pop(g);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errors = e.fieldErrors);
      showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Home delivery')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(widget.garage.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Customers can always pick up their orders. Turn this on if you also deliver.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              key: const Key('delivery-offered'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Deliver shop orders'),
              value: _offered,
              onChanged: (v) => setState(() => _offered = v),
            ),
            if (_offered) ...[
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('delivery-fee'),
                controller: _fee,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Delivery fee (৳)',
                  helperText: '0 for free delivery',
                  errorText: _errors['delivery_fee'],
                ),
                validator: (v) {
                  final n = double.tryParse((v ?? '').trim().isEmpty ? '0' : v!.trim());
                  return n == null || n < 0 || n > 10000 ? 'Enter a fee from 0 to 10,000.' : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('delivery-radius'),
                controller: _radius,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Deliver up to (km)',
                  helperText: widget.garage.location == null
                      ? 'Set your shop on the map (Edit profile) to limit the distance.'
                      : 'Leave empty to deliver anywhere',
                  errorText: _errors['delivery_radius_km'],
                ),
                validator: (v) {
                  if ((v ?? '').trim().isEmpty) return null;
                  final n = double.tryParse(v!.trim());
                  return n == null || n < 1 || n > 200 ? 'Enter 1 to 200 km, or leave it empty.' : null;
                },
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('delivery-save'),
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
