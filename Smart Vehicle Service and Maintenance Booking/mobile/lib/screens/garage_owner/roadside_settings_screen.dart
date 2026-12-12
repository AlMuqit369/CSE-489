import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../models/roadside.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Garage owner: whether this branch goes out to cars that broke down, how
/// far and its call-out fee. Saved straight away; no admin approval needed.
class RoadsideSettingsScreen extends StatefulWidget {
  const RoadsideSettingsScreen({super.key, required this.garage});

  final Garage garage;

  @override
  State<RoadsideSettingsScreen> createState() => _RoadsideSettingsScreenState();
}

class _RoadsideSettingsScreenState extends State<RoadsideSettingsScreen> {
  final _form = GlobalKey<FormState>();
  late bool _offered = widget.garage.roadside.offered;
  late final _fee = TextEditingController(text: _plain(widget.garage.roadside.fee));
  late final _radius = TextEditingController(text: _plain(widget.garage.roadside.radiusKm));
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
      final g = await context.read<GarageApi>().saveRoadside(RoadsideTerms(
        offered: _offered,
        fee: double.tryParse(_fee.text.trim()) ?? 0,
        radiusKm: double.tryParse(_radius.text.trim()) ?? 10,
      ));
      if (!mounted) return;
      showSnack(context, 'Roadside help settings saved.');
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
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Roadside help')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(widget.garage.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
              "When a customer's car breaks down nearby, you get their location and can accept the job. "
              'You charge the call-out fee plus the work when you finish.',
              style: TextStyle(color: AppColors.muted),
            ),
            if (widget.garage.location == null) ...[
              const SizedBox(height: 8),
              const Text(
                'Set your shop on the map first (Edit profile): requests are matched by distance.',
                style: TextStyle(color: AppColors.error),
              ),
            ],
            const SizedBox(height: 12),
            SwitchListTile(
              key: const Key('roadside-offered'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Go out to breakdowns'),
              subtitle: _errors['offers_roadside'] == null
                  ? null
                  : Text(_errors['offers_roadside']!, style: const TextStyle(color: AppColors.error)),
              value: _offered,
              onChanged: (v) => setState(() => _offered = v),
            ),
            if (_offered) ...[
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('roadside-fee'),
                controller: _fee,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Call-out fee (৳)',
                  helperText: 'Shown to customers before they ask; the work is extra',
                  errorText: _errors['roadside_fee'],
                ),
                validator: (v) {
                  final n = double.tryParse((v ?? '').trim().isEmpty ? '0' : v!.trim());
                  return n == null || n < 0 || n > 20000 ? 'Enter a fee from 0 to 20,000.' : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('roadside-radius'),
                controller: _radius,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Go up to (km)',
                  helperText: 'Requests further than this from the shop are not shown',
                  errorText: _errors['roadside_radius_km'],
                ),
                validator: (v) {
                  final n = double.tryParse((v ?? '').trim());
                  return n == null || n < 1 || n > 100 ? 'Enter 1 to 100 km.' : null;
                },
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('roadside-save'),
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
