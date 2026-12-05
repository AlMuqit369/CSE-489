import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/vehicle.dart';
import '../../services/api_client.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';

/// Add a new vehicle, or edit [vehicle] when given. Pops with the saved vehicle.
class VehicleFormScreen extends StatefulWidget {
  const VehicleFormScreen({super.key, this.vehicle});

  final Vehicle? vehicle;

  @override
  State<VehicleFormScreen> createState() => _VehicleFormScreenState();
}

class _VehicleFormScreenState extends State<VehicleFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _registration = TextEditingController(text: widget.vehicle?.registrationNumber);
  late final _make = TextEditingController(text: widget.vehicle?.make);
  late final _model = TextEditingController(text: widget.vehicle?.model);
  late final _year = TextEditingController(text: widget.vehicle?.modelYear?.toString());
  late final _mileage = TextEditingController(text: widget.vehicle?.mileageKm?.toString());
  late VehicleType _type = widget.vehicle?.type ?? VehicleType.sedan;

  bool _saving = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  bool get _isEdit => widget.vehicle != null;

  @override
  void dispose() {
    for (final c in [_registration, _make, _model, _year, _mileage]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clear(String field) {
    if (_serverErrors.containsKey(field) || _formError != null) {
      setState(() {
        _serverErrors = Map.of(_serverErrors)..remove(field);
        _formError = null;
      });
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
    });
    if (!_formKey.currentState!.validate()) return;

    final input = VehicleInput(
      registrationNumber: _registration.text,
      make: _make.text,
      model: _model.text,
      type: _type,
      modelYear: int.tryParse(_year.text.trim()),
      mileageKm: int.tryParse(_mileage.text.trim().replaceAll(',', '')),
    );

    setState(() => _saving = true);
    try {
      final controller = context.read<VehiclesController>();
      final saved = _isEdit
          ? await controller.update(widget.vehicle!.id, input)
          : await controller.add(input);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverErrors = e.fieldErrors;
        _formError = e.message;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text(_isEdit ? 'Edit vehicle' : 'Add vehicle'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_formError != null) FormErrorBanner(_formError!),
              Text('Vehicle type', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in VehicleType.values)
                    ChoiceChip(
                      key: Key('vehicle-type-${t.apiValue}'),
                      avatar: Icon(t.icon, size: 18),
                      label: Text(t.label),
                      selected: _type == t,
                      showCheckmark: false,
                      onSelected: _saving ? null : (_) => setState(() => _type = t),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              TextFormField(
                key: const Key('vehicle-registration'),
                controller: _registration,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Registration number',
                  hintText: 'DHAKA METRO GA 11-2345',
                  prefixIcon: Icon(Icons.pin_outlined),
                ),
                onChanged: (_) => _clear('registration_number'),
                validator: (v) =>
                    Validators.registrationNumber(v) ?? _serverErrors['registration_number'],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('vehicle-make'),
                      controller: _make,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Make', hintText: 'Toyota'),
                      onChanged: (_) => _clear('make'),
                      validator: (v) =>
                          Validators.required(v, 'Enter the make.', max: 80) ?? _serverErrors['make'],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('vehicle-model'),
                      controller: _model,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Model', hintText: 'Corolla'),
                      onChanged: (_) => _clear('model'),
                      validator: (v) =>
                          Validators.required(v, 'Enter the model.', max: 100) ?? _serverErrors['model'],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('vehicle-year'),
                      controller: _year,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Year (optional)', hintText: '2019'),
                      onChanged: (_) => _clear('model_year'),
                      validator: (v) => Validators.modelYear(v) ?? _serverErrors['model_year'],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('vehicle-mileage'),
                      controller: _mileage,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _saving ? null : _save(),
                      decoration: const InputDecoration(
                        labelText: 'Mileage (optional)',
                        hintText: '42650',
                        suffixText: 'km',
                      ),
                      onChanged: (_) => _clear('mileage_km'),
                      validator: (v) => Validators.mileage(v) ?? _serverErrors['mileage_km'],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              FilledButton(
                key: const Key('vehicle-save'),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : Text(_isEdit ? 'Save changes' : 'Add vehicle'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
