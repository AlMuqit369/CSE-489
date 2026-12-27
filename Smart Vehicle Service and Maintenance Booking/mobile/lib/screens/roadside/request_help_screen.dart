import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/geo.dart';
import '../../models/roadside.dart';
import '../../services/api_client.dart';
import '../../services/roadside_api.dart';
import '../../state/auth_controller.dart';
import '../../state/roadside_controller.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/shop_map.dart';
import '../location_picker_screen.dart';
import 'roadside_list_screen.dart';
import 'roadside_request_screen.dart';

/// Customer: the car broke down and can't reach a shop. Say what's wrong,
/// share where you are, and every shop in range that offers roadside help
/// gets the request; the first to accept comes out.
class RequestHelpScreen extends StatefulWidget {
  const RequestHelpScreen({super.key, this.again});

  /// An earlier request to fill the form from (asking again after it closed).
  final RoadsideRequest? again;

  @override
  State<RequestHelpScreen> createState() => _RequestHelpScreenState();
}

class _RequestHelpScreenState extends State<RequestHelpScreen> {
  final _form = GlobalKey<FormState>();
  late final _phone = TextEditingController(text: context.read<AuthController>().user?.phone ?? '');
  late final _note = TextEditingController(text: widget.again?.locationNote);
  late final _description = TextEditingController(text: widget.again?.description);
  late RoadsideProblem? _problem = widget.again?.problem;
  GeoPoint? _location;
  bool _fromGps = false;
  bool _locating = false;
  List<RoadsideHelper>? _helpers;
  int? _vehicleId;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    final vehicles = context.read<VehiclesController>().vehicles;
    if (vehicles.length == 1) _vehicleId = vehicles.first.id;
    final again = widget.again;
    if (again != null) {
      if ((again.contactPhone ?? '').isNotEmpty) _phone.text = again.contactPhone!;
      // Same spot as before; also looks up who can come now.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _setLocation(again.location, fromGps: false);
      });
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    _note.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _useMyLocation() async {
    setState(() => _locating = true);
    final found = await askMyLocation(context, initial: _location, onGpsFailed: () => setState(() => _locating = false));
    if (!mounted) return;
    setState(() => _locating = false);
    if (found != null) await _setLocation(found.$1, fromGps: found.$2);
  }

  Future<void> _pickOnMap() async {
    final p = await Navigator.of(context).push<GeoPoint>(MaterialPageRoute(
      builder: (_) => LocationPickerScreen(
        initial: _location,
        title: 'Where is the car?',
        hint: 'Move the map so the pin is on your car.',
      ),
    ));
    if (p != null && mounted) await _setLocation(p, fromGps: false);
  }

  Future<void> _setLocation(GeoPoint p, {required bool fromGps}) async {
    setState(() {
      _location = p;
      _fromGps = fromGps;
      _helpers = null;
    });
    try {
      final helpers = await context.read<RoadsideApi>().nearby(p);
      if (mounted) setState(() => _helpers = helpers);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    }
  }

  Future<void> _send() async {
    if (_problem == null) {
      showSnack(context, "Choose what's wrong.");
      return;
    }
    if (_location == null) {
      showSnack(context, 'Share where the car is.');
      return;
    }
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _sending = true);
    final roadside = context.read<RoadsideController>();
    try {
      final request = await context.read<RoadsideApi>().create(RoadsideInput(
        problem: _problem!,
        location: _location!,
        contactPhone: _phone.text.trim(),
        description: _description.text,
        locationNote: _note.text,
        vehicleId: _vehicleId,
      ));
      roadside.load();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => RoadsideRequestScreen(requestId: request.id, initial: request),
      ));
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.fieldErrors.values.firstOrNull ?? e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = context.watch<VehiclesController>().vehicles;
    final helpers = _helpers;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Roadside help'),
        actions: [
          IconButton(
            key: const Key('roadside-history'),
            tooltip: 'Past requests',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RoadsideListScreen())),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const Text(
              "Car can't reach a shop? Nearby shops that go out to breakdowns get your request, and the first "
              'to accept comes to you.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 16),
            Text("What's wrong?", style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in RoadsideProblem.values)
                  ChoiceChip(
                    key: Key('problem-${p.apiValue}'),
                    avatar: Icon(p.icon, size: 18),
                    label: Text(p.label),
                    selected: _problem == p,
                    onSelected: (_) => setState(() => _problem = p),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Where is the car?', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (_location != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: 160,
                  child: ShopMap(
                    key: ValueKey(_location),
                    center: _location!,
                    zoom: 15,
                    interactive: false,
                    pins: [MapPin(point: _location!, icon: Icons.car_crash, color: AppColors.error)],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _fromGps ? 'Your current location' : 'Picked on the map · ${_location!.label}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const Key('help-my-location'),
                    onPressed: _locating ? null : _useMyLocation,
                    icon: _locating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location),
                    label: const Text('Use my location'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('help-pick-map'),
                    onPressed: _pickOnMap,
                    icon: const Icon(Icons.pin_drop_outlined),
                    label: const Text('Pick on map'),
                  ),
                ),
              ],
            ),
            if (_location != null) ...[
              const SizedBox(height: 12),
              if (helpers == null)
                const LinearProgressIndicator()
              else if (helpers.isEmpty)
                Container(
                  key: const Key('help-nobody'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text(
                    'No shop near this spot offers roadside help right now. Try calling a garage from the Garages tab.',
                  ),
                )
              else
                AppCard(
                  key: const Key('help-helpers'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${helpers.length} shop${helpers.length == 1 ? '' : 's'} nearby can come',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      for (final h in helpers)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              const Icon(Icons.storefront_outlined, size: 16, color: AppColors.primary),
                              const SizedBox(width: 6),
                              Expanded(child: Text(h.name)),
                              Text(
                                '${formatDistance(h.distanceKm)} · call-out ${formatBdt(h.fee)}',
                                style: const TextStyle(fontSize: 12, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('help-note'),
              controller: _note,
              maxLength: 255,
              decoration: const InputDecoration(
                labelText: 'Landmark (optional)',
                hintText: 'e.g. opposite the metro gate, left lane',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('help-description'),
              controller: _description,
              maxLength: 1000,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'What happened? (optional)',
                hintText: 'e.g. clicks but will not crank',
                counterText: '',
              ),
            ),
            if (vehicles.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<int?>(
                dropdownColor: Colors.white,
                key: const Key('help-vehicle'),
                initialValue: _vehicleId,
                decoration: const InputDecoration(labelText: 'Vehicle'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Not saying')),
                  for (final v in vehicles)
                    DropdownMenuItem(value: v.id, child: Text('${v.displayName} · ${v.registrationNumber}')),
                ],
                onChanged: (v) => setState(() => _vehicleId = v),
              ),
            ],
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('help-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone',
                helperText: 'Only the shop that accepts sees it.',
              ),
              validator: (v) {
                final digits = (v ?? '').replaceAll(RegExp(r'[\s-]'), '').replaceFirst(RegExp(r'^\+?880(?=1)'), '0');
                return RegExp(r'^01[3-9]\d{8}$').hasMatch(digits) ? null : 'Enter an 11-digit mobile number, e.g. 01712345678.';
              },
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('help-send'),
              onPressed: _sending || (helpers != null && helpers.isEmpty) ? null : _send,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: AppColors.error,
              ),
              icon: const Icon(Icons.sos),
              label: Text(_sending ? 'Sending…' : 'Ask for help'),
            ),
            const SizedBox(height: 8),
            const Text(
              'You pay the shop when the work is done: its call-out fee plus the work, in cash or online.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
