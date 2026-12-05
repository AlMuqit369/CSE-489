import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';

/// Create or edit the owner's garage profile. Pops with the saved [Garage].
class GarageProfileFormScreen extends StatefulWidget {
  const GarageProfileFormScreen({super.key, this.garage});

  final Garage? garage;

  @override
  State<GarageProfileFormScreen> createState() => _GarageProfileFormScreenState();
}

class _GarageProfileFormScreenState extends State<GarageProfileFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.garage?.name);
  late final _description = TextEditingController(text: widget.garage?.description);
  late final _phone = TextEditingController(text: widget.garage?.businessPhone);
  late final _whatsapp = TextEditingController(text: widget.garage?.whatsappNumber);
  late final _email = TextEditingController(text: widget.garage?.email);
  late final _address = TextEditingController(text: widget.garage?.address);
  late final _area = TextEditingController(text: widget.garage?.area);
  late TimeOfDay? _opens = _parse(widget.garage?.opensAt);
  late TimeOfDay? _closes = _parse(widget.garage?.closesAt);

  bool _saving = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  static TimeOfDay? _parse(String? hhmm) {
    if (hhmm == null) return null;
    final parts = hhmm.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  static String? _format(TimeOfDay? t) => t == null
      ? null
      : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    for (final c in [_name, _description, _phone, _whatsapp, _email, _address, _area]) {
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

  Future<void> _pickTime(bool opening) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: (opening ? _opens : _closes) ??
          (opening ? const TimeOfDay(hour: 9, minute: 0) : const TimeOfDay(hour: 20, minute: 0)),
    );
    if (picked != null) {
      setState(() {
        opening ? _opens = picked : _closes = picked;
        _serverErrors = Map.of(_serverErrors)..remove('closes_at')..remove('opens_at');
      });
    }
  }

  String? _hoursError() {
    if (_serverErrors['closes_at'] != null) return _serverErrors['closes_at'];
    if ((_opens == null) != (_closes == null)) return 'Set both opening and closing time.';
    if (_opens != null && _closes != null && _format(_closes)!.compareTo(_format(_opens)!) <= 0) {
      return 'Closing time must be after opening time.';
    }
    return null;
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
    });
    final hoursOk = _hoursError() == null;
    if (!_formKey.currentState!.validate() || !hoursOk) {
      setState(() {}); // show hours error
      return;
    }

    setState(() => _saving = true);
    try {
      final saved = await context.read<GarageApi>().saveMyGarage(GarageProfileInput(
            name: _name.text,
            description: _description.text,
            businessPhone: _phone.text,
            whatsappNumber: _whatsapp.text,
            email: _email.text,
            address: _address.text,
            area: _area.text,
            opensAt: _format(_opens),
            closesAt: _format(_closes),
          ));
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

  Widget _field(
    String field,
    TextEditingController controller,
    String label, {
    IconData? icon,
    String? hint,
    String? Function(String?)? validator,
    TextInputType? keyboard,
    int maxLines = 1,
    TextCapitalization caps = TextCapitalization.none,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        key: Key('garage-$field'),
        controller: controller,
        keyboardType: keyboard,
        maxLines: maxLines,
        textCapitalization: caps,
        textInputAction: maxLines > 1 ? TextInputAction.newline : TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: icon == null ? null : Icon(icon),
          alignLabelWithHint: maxLines > 1,
        ),
        onChanged: (_) => _clear(field),
        validator: (v) => validator?.call(v) ?? _serverErrors[field],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hoursError = _hoursError();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text(widget.garage == null ? 'Create garage profile' : 'Edit garage profile'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_formError != null) FormErrorBanner(_formError!),
              _field('name', _name, 'Garage name',
                  icon: Icons.storefront_outlined,
                  hint: 'Greenline Auto Care',
                  caps: TextCapitalization.words,
                  validator: (v) => Validators.required(v, 'Enter the garage name.', max: 160)),
              _field('description', _description, 'About the garage (optional)',
                  maxLines: 3,
                  caps: TextCapitalization.sentences,
                  validator: (v) => (v?.length ?? 0) > 2000 ? 'Too long (max 2000).' : null),
              _field('business_phone', _phone, 'Business phone',
                  icon: Icons.call_outlined,
                  hint: '01XXXXXXXXX',
                  keyboard: TextInputType.phone,
                  validator: Validators.phone),
              _field('whatsapp_number', _whatsapp, 'WhatsApp (optional)',
                  icon: Icons.chat_outlined,
                  keyboard: TextInputType.phone,
                  validator: Validators.optionalPhone),
              _field('email', _email, 'Business email (optional)',
                  icon: Icons.mail_outline,
                  keyboard: TextInputType.emailAddress,
                  validator: Validators.optionalEmail),
              _field('address', _address, 'Address',
                  icon: Icons.place_outlined,
                  hint: 'House 21, Road 7, Dhanmondi, Dhaka',
                  validator: (v) => (v?.trim().length ?? 0) < 5 ? 'Enter the full address.' : null),
              _field('area', _area, 'Area (optional)',
                  icon: Icons.map_outlined,
                  hint: 'Dhanmondi',
                  caps: TextCapitalization.words),
              Text('Opening hours (optional)', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : () => _pickTime(true),
                      icon: const Icon(Icons.wb_sunny_outlined),
                      label: Text(_opens == null ? 'Opens' : 'Opens ${_format(_opens)}'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : () => _pickTime(false),
                      icon: const Icon(Icons.nights_stay_outlined),
                      label: Text(_closes == null ? 'Closes' : 'Closes ${_format(_closes)}'),
                    ),
                  ),
                ],
              ),
              if (_opens != null || _closes != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _opens = _closes = null),
                    child: const Text('Clear hours'),
                  ),
                ),
              if (hoursError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(hoursError, style: const TextStyle(color: AppColors.error, fontSize: 12)),
                ),
              const SizedBox(height: 24),
              FilledButton(
                key: const Key('garage-save'),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                      )
                    : Text(widget.garage == null ? 'Create garage' : 'Save profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
