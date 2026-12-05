import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/booking.dart';
import '../../services/api_client.dart';
import '../../state/auth_controller.dart';
import '../../state/bookings_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Asks for an optional reason. Owns its text controller so it is disposed
/// only after the dialog's closing animation has finished.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.isReject});

  final bool isReject;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isReject ? 'Reject this booking?' : 'Cancel this booking?'),
      content: TextField(
        key: const Key('status-reason'),
        controller: _controller,
        maxLength: 500,
        maxLines: 2,
        decoration: InputDecoration(
          labelText: widget.isReject ? 'Reason for the customer (optional)' : 'Reason (optional)',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Keep booking')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(widget.isReject ? 'Reject' : 'Cancel booking'),
        ),
      ],
    );
  }
}

/// One booking: details, status timeline and the actions the user may take.
class BookingDetailsScreen extends StatefulWidget {
  const BookingDetailsScreen({super.key, required this.bookingId, this.initial, this.justBooked = false});

  final int bookingId;
  final Booking? initial;
  final bool justBooked;

  @override
  State<BookingDetailsScreen> createState() => _BookingDetailsScreenState();
}

class _BookingDetailsScreenState extends State<BookingDetailsScreen> {
  late Booking? _booking = widget.initial;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b = await context.read<BookingsController>().refreshOne(widget.bookingId);
      if (mounted) setState(() => _booking = b);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _change(BookingStatus target) async {
    final needsReason = target == BookingStatus.rejected || target == BookingStatus.cancelled;
    String? note;
    if (needsReason) {
      final result = await _askReason(target);
      if (result == null) return; // dialog dismissed
      note = result;
    }
    if (!mounted) return;

    setState(() => _busy = true);
    try {
      final b = await context.read<BookingsController>().changeStatus(widget.bookingId, target, note: note);
      if (!mounted) return;
      setState(() => _booking = b);
      showSnack(context, 'Booking ${b.status.label.toLowerCase()}');
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.message);
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askReason(BookingStatus target) => showDialog<String>(
        context: context,
        builder: (_) => _ReasonDialog(isReject: target == BookingStatus.rejected),
      );

  @override
  Widget build(BuildContext context) {
    final b = _booking;
    final isOwner = context.select<AuthController, bool>((a) => a.user?.role == UserRole.garageOwner);

    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Booking details')),
      body: b == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : EmptyState(icon: Icons.error_outline, title: 'Could not load booking', message: _error),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  if (widget.justBooked)
                    Container(
                      padding: const EdgeInsets.all(14),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: AppColors.mintDeep,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.check_circle, color: AppColors.primary),
                          SizedBox(width: 10),
                          Expanded(child: Text('Booking request sent! The garage will confirm it soon.')),
                        ],
                      ),
                    ),
                  _header(b),
                  const SizedBox(height: 16),
                  _details(b, isOwner),
                  if (b.nextStatuses.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _actions(b),
                  ],
                  const SizedBox(height: 24),
                  Text('Timeline', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  _timeline(b),
                ],
              ),
            ),
    );
  }

  Widget _header(Booking b) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  b.code,
                  key: const Key('booking-code'),
                  style: const TextStyle(color: Colors.white70, letterSpacing: 1),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  b.status.label.toUpperCase(),
                  key: const Key('booking-status'),
                  style: TextStyle(color: b.status.color, fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            b.serviceName,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '${formatDate(b.start)} · ${formatTime(b.start)} – ${formatTime(b.end)}',
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(b.status.description, style: const TextStyle(color: Colors.white70)),
        ],
      ),
    );
  }

  Widget _details(Booking b, bool isOwner) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          if (isOwner)
            ListTile(
              leading: const Icon(Icons.person_outline, color: AppColors.primary),
              title: Text(b.customerName),
              subtitle: Text(b.customerPhone ?? 'Customer'),
              trailing: b.customerPhone == null
                  ? null
                  : IconButton(
                      tooltip: 'Copy phone number',
                      icon: const Icon(Icons.copy, size: 20),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: b.customerPhone!));
                        showSnack(context, 'Phone copied: ${b.customerPhone}');
                      },
                    ),
            )
          else
            ListTile(
              leading: const Icon(Icons.garage_outlined, color: AppColors.primary),
              title: Text(b.garageName),
              subtitle: Text([if (b.garageArea != null) b.garageArea!, if (b.garageAddress != null) b.garageAddress!].join(' · ')),
              trailing: b.garagePhone == null
                  ? null
                  : IconButton(
                      tooltip: 'Copy garage phone',
                      icon: const Icon(Icons.copy, size: 20),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: b.garagePhone!));
                        showSnack(context, 'Phone copied: ${b.garagePhone}');
                      },
                    ),
            ),
          ListTile(
            leading: Icon(b.vehicleType.icon, color: AppColors.primary),
            title: Text(b.vehicleName),
            subtitle: Text(b.vehicleRegistration),
          ),
          ListTile(
            leading: const Icon(Icons.payments_outlined, color: AppColors.primary),
            title: Text('From ${formatBdt(b.startingPrice)}'),
            subtitle: const Text('Final price is confirmed by the garage'),
          ),
          if (b.issueDescription != null && b.issueDescription!.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.notes, color: AppColors.primary),
              title: Text(b.issueDescription!),
              subtitle: const Text('Problem described by the customer'),
            ),
        ],
      ),
    );
  }

  Widget _actions(Booking b) {
    final primary = b.nextStatuses.where((s) => s != BookingStatus.rejected && s != BookingStatus.cancelled);
    final destructive = b.nextStatuses.where((s) => s == BookingStatus.rejected || s == BookingStatus.cancelled);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in primary)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton(
              key: Key('booking-action-${s.apiValue}'),
              onPressed: _busy ? null : () => _change(s),
              child: Text(actionLabel(s)),
            ),
          ),
        for (final s in destructive)
          OutlinedButton(
            key: Key('booking-action-${s.apiValue}'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: const BorderSide(color: AppColors.error),
              minimumSize: const Size.fromHeight(50),
            ),
            onPressed: _busy ? null : () => _change(s),
            child: Text(actionLabel(s)),
          ),
      ],
    );
  }

  Widget _timeline(Booking b) {
    if (b.history.isEmpty) {
      return const Text('No updates yet.', style: TextStyle(color: AppColors.muted));
    }
    return AppCard(
      child: Column(
        children: [
          for (var i = 0; i < b.history.length; i++)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Icon(b.history[i].newStatus.icon, color: b.history[i].newStatus.color, size: 22),
                    if (i < b.history.length - 1) Container(width: 2, height: 34, color: AppColors.border),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(b.history[i].newStatus.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          [
                            '${formatDate(b.history[i].changedAt)} ${formatTime(b.history[i].changedAt)}',
                            if (b.history[i].changedBy != null) b.history[i].changedBy!,
                          ].join(' · '),
                          style: const TextStyle(color: AppColors.muted, fontSize: 12),
                        ),
                        if (b.history[i].note != null && b.history[i].note!.isNotEmpty)
                          Text('“${b.history[i].note}”'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
