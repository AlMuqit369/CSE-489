import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance.dart';
import '../../models/vehicle.dart';
import '../../services/api_client.dart';
import '../../services/vehicle_api.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';
import 'maintenance_widgets.dart';

/// Log a service done outside the app, or edit/delete one logged earlier.
/// Pops with true when something changed.
class ServiceRecordFormScreen extends StatefulWidget {
  const ServiceRecordFormScreen({super.key, required this.vehicle, this.record});

  final Vehicle vehicle;
  final ServiceRecord? record;

  @override
  State<ServiceRecordFormScreen> createState() => _ServiceRecordFormScreenState();
}

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

String _plain(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

class _ServiceRecordFormScreenState extends State<ServiceRecordFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.record?.title);
  late final _odometer = TextEditingController(text: widget.record?.odometerKm?.toString());
  late final _garage = TextEditingController(text: widget.record?.garageName);
  late final _cost = TextEditingController(text: widget.record?.cost == null ? null : _plain(widget.record!.cost!));
  late final _notes = TextEditingController(text: widget.record?.notes);
  late DateTime _date = widget.record?.serviceDate ?? _today();
  late DateTime? _warranty = widget.record?.warrantyUntil;

  bool _saving = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  bool get _isEdit => widget.record != null;

  @override
  void dispose() {
    for (final c in [_title, _odometer, _garage, _cost, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clear(String field) {
    if (_serverErrors.containsKey(field)) setState(() => _serverErrors = Map.of(_serverErrors)..remove(field));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1990),
      lastDate: _today(),
      helpText: 'Service date',
    );
    if (picked != null) {
      setState(() => _date = picked);
      _clear('service_date');
    }
  }

  Future<void> _pickWarranty() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _warranty ?? DateTime(_date.year, _date.month + 6, _date.day),
      firstDate: _date,
      lastDate: DateTime(_date.year + 10, _date.month, _date.day),
      helpText: 'Warranty ends',
    );
    if (picked != null) {
      setState(() => _warranty = picked);
      _clear('warranty_until');
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
    });
    if (!_formKey.currentState!.validate()) return;
    final input = ServiceRecordInput(
      title: _title.text,
      serviceDate: _date,
      odometerKm: int.tryParse(_odometer.text.trim()),
      garageName: _garage.text,
      cost: double.tryParse(_cost.text.trim()),
      warrantyUntil: _warranty,
      notes: _notes.text,
    );
    setState(() => _saving = true);
    try {
      final api = context.read<VehicleApi>();
      final (_, vehicle) = _isEdit
          ? await api.updateRecord(widget.vehicle.id, widget.record!.id, input)
          : await api.addRecord(widget.vehicle.id, input);
      if (!mounted) return;
      context.read<VehiclesController>().replace(vehicle);
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmDelete(
      context,
      title: 'Delete this service?',
      message: '${widget.record!.title} on ${shortDate(widget.record!.serviceDate)} will be removed from the history.',
    );
    if (!ok || !mounted) return;
    try {
      await context.read<VehicleApi>().deleteRecord(widget.vehicle.id, widget.record!.id);
      if (!mounted) return;
      await context.read<VehiclesController>().refresh();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _warranty;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text(_isEdit ? 'Edit service' : 'Log a service'),
        actions: [
          if (_isEdit)
            IconButton(
              key: const Key('record-delete'),
              tooltip: 'Delete',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_formError != null) FormErrorBanner(_formError!),
              if (!_isEdit)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'For work done outside the app. Services booked here are added when the vehicle is delivered.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
              TextFormField(
                key: const Key('record-title'),
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'What was done?', hintText: 'Oil change'),
                onChanged: (_) => _clear('title'),
                validator: (v) =>
                    (v ?? '').trim().length < 2 ? 'Say what was done, e.g. Oil change.' : _serverErrors['title'],
              ),
              const SizedBox(height: 12),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Date',
                  errorText: _serverErrors['service_date'],
                  suffixIcon: const Icon(Icons.event_outlined),
                ),
                child: InkWell(
                  key: const Key('record-date'),
                  onTap: _pickDate,
                  child: Text(formatDate(_date)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('record-odometer'),
                      controller: _odometer,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Odometer (km)'),
                      onChanged: (_) => _clear('odometer_km'),
                      validator: (v) => _serverErrors['odometer_km'],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('record-cost'),
                      controller: _cost,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: const InputDecoration(labelText: 'Cost (BDT)'),
                      onChanged: (_) => _clear('cost'),
                      validator: (v) {
                        final t = (v ?? '').trim();
                        if (t.isNotEmpty && double.tryParse(t) == null) return 'Enter an amount.';
                        return _serverErrors['cost'];
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('record-garage'),
                controller: _garage,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Where (optional)', hintText: 'Garage or shop name'),
                onChanged: (_) => _clear('garage_name'),
                validator: (v) => _serverErrors['garage_name'],
              ),
              const SizedBox(height: 12),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Warranty until (optional)',
                  errorText: _serverErrors['warranty_until'],
                  suffixIcon: w == null
                      ? const Icon(Icons.verified_user_outlined)
                      : IconButton(
                          key: const Key('record-warranty-clear'),
                          tooltip: 'No warranty',
                          onPressed: () => setState(() => _warranty = null),
                          icon: const Icon(Icons.close),
                        ),
                ),
                child: InkWell(
                  key: const Key('record-warranty'),
                  onTap: _pickWarranty,
                  child: Text(
                    w == null ? 'No warranty' : formatDate(w),
                    style: TextStyle(color: w == null ? AppColors.muted : null),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('record-notes'),
                controller: _notes,
                maxLines: 3,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'Parts used, next service advice…',
                  alignLabelWithHint: true,
                  errorText: _serverErrors['notes'],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('record-save'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(_isEdit ? 'Save changes' : 'Add to history'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
