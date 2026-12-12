import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';
import 'service_request_widgets.dart';

/// Pick which catalogue services the garage offers and set their prices.
/// Pops with the updated [Garage].
class GarageServicesScreen extends StatefulWidget {
  const GarageServicesScreen({super.key, required this.current});

  final List<OfferedService> current;

  @override
  State<GarageServicesScreen> createState() => _GarageServicesScreenState();
}

class _Row {
  _Row({required this.selected, String price = '', String minutes = '', this.available = true})
      : price = TextEditingController(text: price),
        minutes = TextEditingController(text: minutes);

  bool selected;
  bool available;
  final TextEditingController price;
  final TextEditingController minutes;

  void dispose() {
    price.dispose();
    minutes.dispose();
  }
}

class _GarageServicesScreenState extends State<GarageServicesScreen> {
  final _formKey = GlobalKey<FormState>();
  List<ServiceCategory>? _catalogue;
  final Map<int, _Row> _rows = {};
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final r in _rows.values) {
      r.dispose();
    }
    super.dispose();
  }

  String _priceText(double p) => p == p.roundToDouble() ? p.toStringAsFixed(0) : p.toStringAsFixed(2);

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final list = await context.read<GarageApi>().serviceCatalogue();
      final current = {for (final s in widget.current) s.serviceId: s};
      for (final c in list) {
        final existing = current[c.id];
        _rows[c.id] ??= _Row(
          selected: existing != null,
          price: existing == null ? '' : _priceText(existing.startingPrice),
          minutes: existing?.estimatedMinutes?.toString() ?? '',
          available: existing?.isAvailable ?? true,
        );
      }
      if (mounted) setState(() => _catalogue = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    final offered = [
      for (final c in _catalogue!)
        if (_rows[c.id]!.selected)
          OfferedService(
            serviceId: c.id,
            name: c.name,
            startingPrice: double.parse(_rows[c.id]!.price.text.trim().replaceAll(',', '')),
            estimatedMinutes: int.tryParse(_rows[c.id]!.minutes.text.trim()),
            isAvailable: _rows[c.id]!.available,
          ),
      // Services an admin removed from the catalogue aren't shown here; keep
      // them unchanged so saving doesn't silently delete their price.
      for (final s in widget.current)
        if (!_catalogue!.any((c) => c.id == s.serviceId)) s,
    ];

    setState(() => _saving = true);
    try {
      final garage = await context.read<GarageApi>().saveMyServices(offered);
      if (mounted) Navigator.of(context).pop(garage);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalogue = _catalogue;
    final selectedCount = _rows.values.where((r) => r.selected).length;

    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Services & prices')),
      body: catalogue == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      FormErrorBanner(_error!),
                      TextButton(onPressed: _load, child: const Text('Try again')),
                    ]),
            )
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
                children: [
                  const Text(
                    'Tick the services you offer and enter a starting price. Customers see "from" prices.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 12),
                  for (final c in catalogue) ...[
                    _serviceCard(c, _rows[c.id]!),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 10),
                  const ServiceRequestsSection(),
                ],
              ),
            ),
      bottomNavigationBar: catalogue == null
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                key: const Key('services-save'),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : Text('Save $selectedCount service${selectedCount == 1 ? '' : 's'}'),
              ),
            ),
    );
  }

  Widget _serviceCard(ServiceCategory c, _Row row) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
      child: Column(
        children: [
          CheckboxListTile(
            key: Key('service-${c.id}'),
            value: row.selected,
            onChanged: _saving ? null : (v) => setState(() => row.selected = v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: c.description == null ? null : Text(c.description!),
          ),
          if (row.selected) ...[
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: Key('service-${c.id}-price'),
                      controller: row.price,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: const InputDecoration(labelText: 'From price', prefixText: '৳ '),
                      validator: Validators.price,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: Key('service-${c.id}-minutes'),
                      controller: row.minutes,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Duration', suffixText: 'min'),
                      validator: Validators.minutes,
                    ),
                  ),
                ],
              ),
            ),
            SwitchListTile(
              value: row.available,
              onChanged: _saving ? null : (v) => setState(() => row.available = v),
              contentPadding: const EdgeInsets.only(left: 12),
              dense: true,
              title: const Text('Show to customers'),
            ),
          ],
        ],
      ),
    );
  }
}
