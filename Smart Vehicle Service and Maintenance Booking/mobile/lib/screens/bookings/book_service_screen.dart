import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/booking.dart';
import '../../models/garage.dart';
import '../../services/api_client.dart';
import '../../services/booking_api.dart';
import '../../state/bookings_controller.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';
import '../vehicles/vehicles_screen.dart';
import 'booking_details_screen.dart';

/// Customer books a service at [garage]: service → vehicle → date → time.
class BookServiceScreen extends StatefulWidget {
  const BookServiceScreen({super.key, required this.garage, this.initialServiceId, this.today});

  final Garage garage;
  final int? initialServiceId;

  /// Overrides "today" (used by tests).
  final DateTime? today;

  static const daysShown = 14;

  @override
  State<BookServiceScreen> createState() => _BookServiceScreenState();
}

class _BookServiceScreenState extends State<BookServiceScreen> {
  late final List<OfferedService> _services = widget.garage.services.where((s) => s.isAvailable).toList();
  late final DateTime _today = _dateOnly(widget.today ?? DateTime.now());
  late final List<DateTime> _days = [
    for (var i = 0; i < BookServiceScreen.daysShown; i++) DateTime(_today.year, _today.month, _today.day + i),
  ];
  final _issue = TextEditingController();

  late int? _serviceId = widget.initialServiceId ?? (_services.length == 1 ? _services.first.serviceId : null);
  int? _vehicleId;
  late DateTime _date = _days.first;
  String? _time;

  List<TimeSlot>? _slots;
  bool _slotsLoading = false;
  String? _slotsError;
  int _slotsRequest = 0;

  bool _submitting = false;
  String? _formError;
  Map<String, String> _fieldErrors = const {};

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    final vehicles = context.read<VehiclesController>().vehicles;
    if (vehicles.length == 1) _vehicleId = vehicles.first.id;
    _loadSlots();
  }

  @override
  void dispose() {
    _issue.dispose();
    super.dispose();
  }

  OfferedService? get _service => _services.where((s) => s.serviceId == _serviceId).firstOrNull;

  Future<void> _loadSlots() async {
    final serviceId = _serviceId;
    if (serviceId == null) {
      setState(() => _slots = null);
      return;
    }
    final request = ++_slotsRequest;
    setState(() {
      _slotsLoading = true;
      _slotsError = null;
      _time = null;
    });
    try {
      final slots = await context.read<BookingApi>().availability(
        garageId: widget.garage.id,
        serviceId: serviceId,
        date: _date,
      );
      if (!mounted || request != _slotsRequest) return;
      setState(() => _slots = slots);
    } on ApiException catch (e) {
      if (!mounted || request != _slotsRequest) return;
      setState(() {
        _slots = null;
        _slotsError = e.message;
      });
    } finally {
      if (mounted && request == _slotsRequest) setState(() => _slotsLoading = false);
    }
  }

  Future<void> _addVehicle() async {
    await VehiclesScreen.openForm(context);
    if (!mounted) return;
    final vehicles = context.read<VehiclesController>().vehicles;
    if (vehicles.isNotEmpty) setState(() => _vehicleId = vehicles.first.id);
  }

  String? get _missing {
    if (_serviceId == null) return 'Choose a service.';
    if (_vehicleId == null) return 'Choose your vehicle.';
    if (_time == null) return 'Choose a time.';
    return null;
  }

  Future<void> _submit() async {
    final missing = _missing;
    if (missing != null) {
      setState(() => _formError = missing);
      return;
    }
    setState(() {
      _submitting = true;
      _formError = null;
      _fieldErrors = const {};
    });
    try {
      final booking = await context.read<BookingsController>().create(
        BookingRequest(
          garageId: widget.garage.id,
          serviceId: _serviceId!,
          vehicleId: _vehicleId!,
          date: _date,
          time: _time!,
          issueDescription: _issue.text,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => BookingDetailsScreen(bookingId: booking.id, initial: booking, justBooked: true),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = e.message;
        _fieldErrors = e.fieldErrors;
      });
      // The slot may have just filled up: refresh the times.
      if (e.statusCode == 409 && e.fieldErrors.containsKey('time')) _loadSlots();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vehicles = context.watch<VehiclesController>().vehicles;
    final service = _service;

    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Book a service')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.garage.name, style: theme.textTheme.titleLarge),
            Text(
              [if (widget.garage.area != null) widget.garage.area!, widget.garage.address].join(' · '),
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 20),

            _StepTitle(number: 1, title: 'Service', error: _fieldErrors['service_id']),
            for (final s in _services)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SelectCard(
                  key: Key('book-service-${s.serviceId}'),
                  selected: s.serviceId == _serviceId,
                  onTap: _submitting
                      ? null
                      : () {
                          setState(() => _serviceId = s.serviceId);
                          _loadSlots();
                        },
                  title: s.name,
                  subtitle: s.estimatedMinutes == null ? null : 'About ${s.estimatedMinutes} min',
                  trailing: '${formatBdt(s.startingPrice)}+',
                ),
              ),
            const SizedBox(height: 12),

            _StepTitle(number: 2, title: 'Vehicle', error: _fieldErrors['vehicle_id']),
            if (vehicles.isEmpty)
              AppCard(
                child: Row(
                  children: [
                    const Expanded(child: Text('Add your vehicle to book a service.')),
                    TextButton(onPressed: _addVehicle, child: const Text('Add vehicle')),
                  ],
                ),
              )
            else
              for (final v in vehicles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _SelectCard(
                    key: Key('book-vehicle-${v.id}'),
                    selected: v.id == _vehicleId,
                    onTap: _submitting ? null : () => setState(() => _vehicleId = v.id),
                    icon: v.type.icon,
                    title: v.displayName,
                    subtitle: '${v.registrationNumber} · ${v.subtitle}',
                  ),
                ),
            const SizedBox(height: 12),

            _StepTitle(number: 3, title: 'Date', error: _fieldErrors['date']),
            SizedBox(
              height: 78,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _days.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) => _DayChip(
                  key: Key('book-day-$i'),
                  day: _days[i],
                  label: i == 0 ? 'Today' : (i == 1 ? 'Tomorrow' : weekdayShort(_days[i])),
                  selected: _days[i] == _date,
                  onTap: _submitting
                      ? null
                      : () {
                          setState(() => _date = _days[i]);
                          _loadSlots();
                        },
                ),
              ),
            ),
            const SizedBox(height: 16),

            _StepTitle(number: 4, title: 'Time', error: _fieldErrors['time']),
            _timeSlots(),
            const SizedBox(height: 16),

            Text('Describe the problem (optional)', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              key: const Key('book-issue'),
              controller: _issue,
              maxLines: 3,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'E.g. squeaking noise when braking'),
            ),
            const SizedBox(height: 8),

            if (service != null && _time != null)
              Container(
                key: const Key('book-summary'),
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(color: AppColors.mintDeep, borderRadius: BorderRadius.circular(16)),
                child: Text(
                  '${service.name} on ${formatDate(_date)} at ${formatHHMM(_time!)}. '
                  'Starting from ${formatBdt(service.startingPrice)}; the garage confirms the final price.',
                ),
              ),
            if (_formError != null) FormErrorBanner(_formError!),
            FilledButton(
              key: const Key('book-submit'),
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                    )
                  : const Text('Request booking'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeSlots() {
    if (_serviceId == null) {
      return const Text('Choose a service to see free times.', style: TextStyle(color: AppColors.muted));
    }
    if (_slotsLoading && _slots == null) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_slotsError != null) {
      return Row(
        children: [
          Expanded(
            child: Text(_slotsError!, style: const TextStyle(color: AppColors.error)),
          ),
          TextButton(onPressed: _loadSlots, child: const Text('Retry')),
        ],
      );
    }
    final slots = _slots ?? const [];
    if (!slots.any((s) => s.available)) {
      return const AppCard(
        child: Text('No free times on this day. Try another date.', style: TextStyle(color: AppColors.muted)),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final s in slots)
          ChoiceChip(
            key: Key('book-slot-${s.time}'),
            label: Text(s.reason == 'full' ? '${formatHHMM(s.time)} · Full' : formatHHMM(s.time)),
            selected: _time == s.time,
            showCheckmark: false,
            onSelected: !s.available || _submitting ? null : (_) => setState(() => _time = s.time),
          ),
      ],
    );
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.number, required this.title, this.error});

  final int number;
  final String title;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: AppColors.primary,
                child: Text('$number', style: const TextStyle(color: Colors.white, fontSize: 12)),
              ),
              const SizedBox(width: 8),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class _SelectCard extends StatelessWidget {
  const _SelectCard({
    super.key,
    required this.selected,
    required this.onTap,
    required this.title,
    this.subtitle,
    this.trailing,
    this.icon,
  });

  final bool selected;
  final VoidCallback? onTap;
  final String title;
  final String? subtitle;
  final String? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.mintDeep : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(
                icon ?? (selected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                color: selected ? AppColors.primary : AppColors.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (subtitle != null) Text(subtitle!, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                  ],
                ),
              ),
              if (trailing != null) Text(trailing!, style: const TextStyle(fontWeight: FontWeight.w700)),
              if (icon != null && selected) const Icon(Icons.check_circle, color: AppColors.primary),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({super.key, required this.day, required this.label, required this.selected, this.onTap});

  final DateTime day;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : AppColors.primaryDark;
    return Material(
      color: selected ? AppColors.primary : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          width: 72,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(color: fg, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${day.day}',
                style: TextStyle(color: fg, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              Text(monthShort(day), style: TextStyle(color: fg, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}
