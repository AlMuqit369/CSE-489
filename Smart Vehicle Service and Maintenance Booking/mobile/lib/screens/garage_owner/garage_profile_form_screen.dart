import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/garage.dart';
import '../../models/geo.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/shop_map.dart';
import '../location_picker_screen.dart';

/// Create or edit the owner's garage profile, or open a new branch
/// ([newBranch], with [garage] as the template). Pops with the saved [Garage].
class GarageProfileFormScreen extends StatefulWidget {
  const GarageProfileFormScreen({super.key, this.garage, this.newBranch = false});

  final Garage? garage;
  final bool newBranch;

  @override
  State<GarageProfileFormScreen> createState() => _GarageProfileFormScreenState();
}

class _GarageProfileFormScreenState extends State<GarageProfileFormScreen> {
  final _formKey = GlobalKey<FormState>();
  // A new branch starts from the current garage's name and contacts; its
  // address and location are its own.
  late final _name = TextEditingController(text: widget.newBranch ? '${widget.garage?.name ?? ''} - ' : widget.garage?.name);
  late final _description = TextEditingController(text: widget.garage?.description);
  late final _phone = TextEditingController(text: widget.garage?.businessPhone);
  late final _whatsapp = TextEditingController(text: widget.garage?.whatsappNumber);
  late final _email = TextEditingController(text: widget.garage?.email);
  late final _address = TextEditingController(text: widget.newBranch ? null : widget.garage?.address);
  late final _area = TextEditingController(text: widget.newBranch ? null : widget.garage?.area);
  late GeoPoint? _location = widget.newBranch ? null : widget.garage?.location;

  /// New garages and branches must be pinned on the map so customers can find them.
  bool get _creating => widget.garage == null || widget.newBranch;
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

  String? get _locationError =>
      _serverErrors['location'] ?? (_creating && _location == null && _triedSave ? 'Pin the garage on the map.' : null);
  bool _triedSave = false;

  Future<void> _pickLocation() async {
    final picked = await Navigator.of(context).push<GeoPoint>(MaterialPageRoute(
      builder: (_) => LocationPickerScreen(
        initial: _location,
        title: 'Garage location',
        hint: 'Move the map so the pin is on your garage. Customers see it and get directions.',
      ),
    ));
    if (picked != null && mounted) {
      setState(() {
        _location = picked;
        _serverErrors = Map.of(_serverErrors)..remove('location');
      });
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
      _triedSave = true;
    });
    final hoursOk = _hoursError() == null;
    final formOk = _formKey.currentState!.validate();
    if (!formOk || !hoursOk || _locationError != null) {
      setState(() {}); // show hours / location errors
      return;
    }

    setState(() => _saving = true);
    final api = context.read<GarageApi>();
    try {
      final input = GarageProfileInput(
            name: _name.text,
            description: _description.text,
            businessPhone: _phone.text,
            whatsappNumber: _whatsapp.text,
            email: _email.text,
            address: _address.text,
            area: _area.text,
            opensAt: _format(_opens),
            closesAt: _format(_closes),
            location: _location,
          );
      final saved = widget.newBranch ? await api.openBranch(input) : await api.saveMyGarage(input);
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

  Widget _locationSection() {
    final loc = _location;
    final error = _locationError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_creating ? 'Location on the map' : 'Location on the map (optional)',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (loc != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 140,
              child: ShopMap(
                key: ValueKey(loc),
                center: loc,
                zoom: 15,
                interactive: false,
                pins: [MapPin(point: loc, icon: Icons.location_on, color: AppColors.error)],
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                loc == null ? 'Not set yet' : 'Pinned at ${loc.label}',
                key: const Key('garage-location-label'),
                style: const TextStyle(color: AppColors.muted),
              ),
            ),
            TextButton.icon(
              key: const Key('garage-set-location'),
              onPressed: _saving ? null : _pickLocation,
              icon: const Icon(Icons.edit_location_alt_outlined),
              label: Text(loc == null ? 'Set on map' : 'Change'),
            ),
          ],
        ),
        if (error != null) Text(error, style: const TextStyle(color: AppColors.error, fontSize: 12)),
      ],
    );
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
        title: Text(widget.newBranch
            ? 'Open a new branch'
            : widget.garage == null
            ? 'Create garage profile'
            : 'Edit garage profile'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_formError != null) FormErrorBanner(_formError!),
              if (widget.newBranch)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'A new branch is checked by an admin before customers can see it. '
                    'Its services, mechanics, stock and bookings are kept separately.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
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
              _locationSection(),
              const SizedBox(height: 20),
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
                    : Text(widget.newBranch
                        ? 'Send branch for approval'
                        : widget.garage == null
                        ? 'Create garage'
                        : 'Save profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
