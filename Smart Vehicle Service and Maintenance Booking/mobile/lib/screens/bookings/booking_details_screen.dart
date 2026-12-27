import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/app_user.dart';
import '../../models/booking.dart';
import '../../models/inventory.dart';
import '../../models/invoice.dart';
import '../../models/mechanic.dart';
import '../../models/quotation.dart';
import '../../services/api_client.dart';
import '../../state/auth_controller.dart';
import '../../state/bookings_controller.dart';
import '../../state/inventory_controller.dart';
import '../../state/vehicles_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/reason_dialog.dart';
import '../reviews/review_widgets.dart';
import '../vehicles/vehicle_details_screen.dart';
import 'inspection_form_screen.dart';
import 'invoice_builder_screen.dart';
import 'invoice_widgets.dart';
import 'parts_widgets.dart';
import 'quotation_builder_screen.dart';
import 'quotation_widgets.dart';
import 'repair_widgets.dart';
import '../../widgets/glass.dart';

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

  /// Opens the inspection form or quotation builder; shows the result.
  Future<void> _open(Widget screen) async {
    final updated = await Navigator.of(context).push<Booking>(MaterialPageRoute(builder: (_) => screen));
    if (updated != null && mounted) setState(() => _booking = updated);
  }

  Future<void> _answer(Booking b, QuotationAnswer answer) async {
    final q = b.latestQuotation!;
    final extraWork = b.approvedQuotation != null;
    final note = await switch (answer) {
      QuotationAnswer.approve => askForReason(
        context,
        title: 'Approve ${formatBdt(q.grandTotal)}?',
        message: extraWork
            ? 'The garage will do the extra work and the new total becomes ${formatBdt(q.grandTotal)}.'
            : 'The garage will start the repair. You pay ${formatBdt(q.grandTotal)} when you collect the vehicle.',
        confirmLabel: 'Approve',
        askReason: false,
        destructive: false,
      ),
      QuotationAnswer.revise => askForReason(
        context,
        title: 'Ask for changes',
        message: 'Tell the garage what to change. They will send you a new quotation.',
        confirmLabel: 'Send request',
        reasonLabel: 'What should change?',
        reasonHint: 'e.g. Please quote a cheaper brand of brake pads',
        requiredMessage: 'Tell the garage what to change.',
        destructive: false,
      ),
      QuotationAnswer.reject => askForReason(
        context,
        title: extraWork ? 'Decline the extra work?' : 'Decline the quotation?',
        message: extraWork
            ? 'The extra work will not be done. The garage carries on with the quotation you already approved.'
            : 'This cancels the booking. Collect your vehicle from the garage.',
        confirmLabel: extraWork ? 'Decline extra work' : 'Decline and cancel',
        reasonRequired: false,
      ),
    };
    if (note == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final updated = await context.read<BookingsController>().respondToQuotation(
        b.id,
        q.id,
        answer,
        note: note.isEmpty ? null : note,
      );
      if (!mounted) return;
      setState(() => _booking = updated);
      showSnack(context, switch (answer) {
        QuotationAnswer.approve => 'Quotation approved',
        QuotationAnswer.revise => 'Change request sent to the garage',
        QuotationAnswer.reject => 'Quotation declined',
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.message);
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Garage owner: give the job to a mechanic, or move it to another one.
  Future<void> _assign(Booking b) async {
    final current = b.mechanic?.status == AssignmentStatus.completed ? null : b.mechanic?.id;
    final picked = await pickMechanic(context, currentId: current);
    if (picked == null || !mounted) return;
    await _run(
      () => context.read<BookingsController>().assignMechanic(b.id, picked.$1, note: picked.$2.isEmpty ? null : picked.$2),
      (updated) => 'Job assigned to ${updated.mechanic?.fullName ?? 'the mechanic'}',
    );
  }

  /// Mechanic: accept the job, or decline it with a reason.
  Future<void> _respondToJob(Booking b, {required bool accept}) async {
    String? note;
    if (!accept) {
      note = await askForReason(
        context,
        title: 'Decline this job?',
        message: 'The garage will give it to another mechanic.',
        confirmLabel: 'Decline job',
        reasonLabel: 'Reason for the garage',
        reasonHint: 'e.g. On leave that day',
        requiredMessage: 'Tell the garage why.',
      );
      if (note == null || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final updated = await context.read<BookingsController>().respondToAssignment(b.id, accept: accept, note: note);
      if (!mounted) return;
      if (updated == null) {
        // Declined: the job is no longer this mechanic's.
        showSnack(context, 'Job declined');
        Navigator.of(context).pop();
        return;
      }
      setState(() => _booking = updated);
      showSnack(context, 'Job accepted');
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.message);
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _postUpdate(Booking b) async {
    final result = await askRepairUpdate(context, currentProgress: b.progressPercent);
    if (result == null || !mounted) return;
    await _run(
      () => context.read<BookingsController>().postRepairUpdate(b.id, result.$1, progressPercent: result.$2),
      (_) => 'Update posted',
    );
  }

  Future<void> _recordPayment(Booking b) async {
    final input = await askPayment(context, balance: b.invoice!.balance);
    if (input == null || !mounted) return;
    await _run(
      () => context.read<BookingsController>().recordPayment(b.id, input),
      (u) => u.invoice?.status == InvoiceStatus.paid
          ? 'Paid in full. You can now hand the vehicle back.'
          : '${formatBdt(input.amount)} recorded. ${formatBdt(u.invoice?.balance ?? 0)} still owed.',
    );
  }

  Future<void> _voidInvoice(Booking b) async {
    final reason = await askForReason(
      context,
      title: 'Void ${b.invoice!.number}?',
      message: 'The customer can no longer pay it. You can then issue a corrected invoice.',
      confirmLabel: 'Void invoice',
      reasonLabel: 'Reason',
      reasonHint: 'e.g. Wrong part price',
      requiredMessage: 'Say why the invoice is void.',
    );
    if (reason == null || !mounted) return;
    await _run(() => context.read<BookingsController>().voidInvoice(b.id, reason), (_) => 'Invoice voided');
  }

  /// Customer: pays through the sandbox gateway.
  Future<void> _payOnline(Booking b, PaymentMethod method, {required bool simulateFailure}) => _run(
    () => context.read<BookingsController>().payOnline(b.id, method, simulateFailure: simulateFailure),
    (u) {
      final attempt = u.invoice?.payments.isEmpty ?? true ? null : u.invoice!.payments.first;
      if (attempt?.status == PaymentStatus.failed) return 'Payment declined. No money was taken; please try again.';
      return 'Payment received. Thank you!';
    },
  );

  /// Customer: rate the garage (from a tapped star) or change the review.
  Future<void> _review(Booking b, {int rating = 0}) async {
    final editing = b.review != null;
    final input = await askReview(context, garageName: b.garageName, initial: b.review, rating: rating);
    if (input == null || !mounted) return;
    final c = context.read<BookingsController>();
    await _run(
      () => editing ? c.editReview(b.id, input) : c.submitReview(b.id, input),
      (_) => editing ? 'Review updated' : 'Thanks for your review!',
    );
  }

  /// Garage owner: reply to the customer's review.
  Future<void> _replyToReview(Booking b) async {
    final reply = await askReply(context, initial: b.review?.reply);
    if (reply == null || !mounted) return;
    await _run(() => context.read<BookingsController>().replyToReview(b.id, reply), (_) => 'Reply posted');
  }

  Future<void> _useParts(Booking b) async {
    final choice = await askUsePart(context);
    if (choice == null || !mounted) return;
    await _run(
      () => context.read<BookingsController>().useParts(b.id, choice.partId, choice.quantity, note: choice.note),
      (_) => 'Took ${formatQty(choice.quantity)} ${choice.unit} of ${choice.name} from stock',
    );
    _refreshStock();
  }

  Future<void> _returnParts(Booking b, PartUsage used) async {
    final choice = await askReturnPart(context, used);
    if (choice == null || !mounted) return;
    await _run(
      () => context.read<BookingsController>().returnParts(b.id, choice.partId, choice.quantity),
      (_) => 'Returned ${formatQty(choice.quantity)} ${choice.unit} of ${choice.name} to stock',
    );
    _refreshStock();
  }

  /// The owner's inventory tab and low-stock alert follow stock used on jobs.
  void _refreshStock() {
    final inventory = context.read<InventoryController>();
    if (mounted && inventory.hasLoaded) inventory.refresh();
  }

  /// Garage staff: parts taken from the garage's stock for this job.
  List<Widget> _partsSection(Booking b) {
    final used = b.partsUsed;
    if (used == null || (used.isEmpty && !b.canUseParts)) return const [];
    return [
      _sectionTitle('Parts from stock'),
      AppCard(
        key: const Key('parts-used-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (used.isEmpty)
              const Text('No parts taken from stock yet.', style: TextStyle(color: AppColors.muted)),
            for (final p in used)
              Row(
                key: Key('part-used-${p.partId}'),
                children: [
                  const Icon(Icons.inventory_2_outlined, size: 18, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(p.name)),
                  Text(p.qtyText, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (b.canReturnParts)
                    TextButton(
                      key: Key('part-return-${p.partId}'),
                      onPressed: _busy ? null : () => _returnParts(b, p),
                      child: const Text('Return'),
                    ),
                ],
              ),
            if (b.canUseParts)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('parts-use'),
                  onPressed: _busy ? null : () => _useParts(b),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Use a part'),
                ),
              ),
            const Text(
              'For stock keeping only. The bill still comes from the approved quotation.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    ];
  }

  /// Runs a booking change, shows the result or the error.
  Future<void> _run(Future<Booking> Function() action, String Function(Booking) done) async {
    setState(() => _busy = true);
    try {
      final updated = await action();
      if (!mounted) return;
      setState(() => _booking = updated);
      showSnack(context, done(updated));
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.message);
      _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askReason(BookingStatus target) => showGlassDialog<String>(
        context: context,
        builder: (_) => _ReasonDialog(isReject: target == BookingStatus.rejected),
      );

  @override
  Widget build(BuildContext context) {
    final b = _booking;
    final role = context.select<AuthController, UserRole?>((a) => a.user?.role);
    final isOwner = role == UserRole.garageOwner;
    // Garage staff (owner or mechanic) see the customer rather than the garage.
    final isStaff = isOwner || role == UserRole.mechanic;

    return Scaffold(
      appBar: AppBar(title: const Text('Booking details')),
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
                        color: AppColors.sage,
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
                  _header(b, role),
                  const SizedBox(height: 16),
                  _details(b, isStaff),
                  ..._mechanicSection(b, role),
                  ..._inspectionSection(b, role),
                  ..._quotationSection(b, isStaff),
                  ..._progressSection(b),
                  ..._partsSection(b),
                  ..._invoiceSection(b, role),
                  ..._reviewSection(b, role),
                  ..._nextServiceSection(b, role),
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

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  List<Widget> _mechanicSection(Booking b, UserRole? role) {
    final m = b.mechanic;
    if (role == UserRole.mechanic) {
      if (!b.canRespondAssignment) return const [];
      return [
        _sectionTitle('New job'),
        const AppCard(
          child: Text(
            'The garage gave you this job. Accept it to start the inspection and post progress for the customer.',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('job-decline'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _busy ? null : () => _respondToJob(b, accept: false),
                child: const Text('Decline'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                key: const Key('job-accept'),
                onPressed: _busy ? null : () => _respondToJob(b, accept: true),
                child: const Text('Accept job'),
              ),
            ),
          ],
        ),
      ];
    }
    if (role == UserRole.customer) {
      // Customers meet the mechanic once they have taken the job.
      if (m == null || m.status == AssignmentStatus.assigned) return const [];
      return [
        _sectionTitle('Your mechanic'),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ListTile(
            key: const Key('booking-mechanic'),
            leading: const Icon(Icons.engineering_outlined, color: AppColors.primary),
            title: Text(m.fullName),
            subtitle: const Text('Working on your vehicle'),
          ),
        ),
      ];
    }
    if (m == null && !b.canAssignMechanic) return const [];
    return [
      _sectionTitle('Mechanic'),
      AppCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ListTile(
          key: const Key('booking-mechanic'),
          leading: const Icon(Icons.engineering_outlined, color: AppColors.primary),
          title: Text(m?.fullName ?? 'No mechanic yet'),
          subtitle: Text(m == null
              ? 'Give this job to one of your mechanics.'
              : switch (m.status) {
                  AssignmentStatus.assigned => 'Waiting for them to accept',
                  AssignmentStatus.accepted => 'Working on this job',
                  _ => m.status.label,
                }),
          trailing: m == null ? null : StatusPill(label: m.status.label, color: m.status.color),
        ),
      ),
      if (b.canAssignMechanic)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            key: const Key('mechanic-assign'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy ? null : () => _assign(b),
            icon: Icon(m == null ? Icons.person_add_alt_1 : Icons.swap_horiz),
            label: Text(m == null ? 'Assign mechanic' : 'Change mechanic'),
          ),
        ),
    ];
  }

  List<Widget> _progressSection(Booking b) {
    final started = const {
      BookingStatus.inProgress,
      BookingStatus.completed,
      BookingStatus.readyForPickup,
      BookingStatus.delivered,
    }.contains(b.status);
    if (b.repairUpdates.isEmpty && !b.canPostUpdate && !started) return const [];
    return [
      _sectionTitle('Repair progress'),
      RepairProgressCard(booking: b),
      if (b.canPostUpdate)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            key: const Key('update-post'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy ? null : () => _postUpdate(b),
            icon: const Icon(Icons.add_comment_outlined),
            label: const Text('Post progress update'),
          ),
        ),
    ];
  }

  List<Widget> _invoiceSection(Booking b, UserRole? role) {
    final inv = b.invoice;
    if (inv == null && !b.canCreateInvoice) return const [];
    return [
      _sectionTitle(inv?.status == InvoiceStatus.paid ? 'Receipt' : 'Invoice & payment'),
      if (inv != null)
        InvoiceCard(invoice: inv)
      else
        const AppCard(
          child: Text(
            'The work is done. Check the final bill and send the invoice to the customer.',
            style: TextStyle(color: AppColors.muted),
          ),
        ),
      if (b.canCreateInvoice)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FilledButton.icon(
            key: const Key('invoice-create'),
            onPressed: _busy ? null : () => _open(InvoiceBuilderScreen(booking: b)),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Create invoice'),
          ),
        ),
      if (b.canRecordPayment)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FilledButton.icon(
            key: const Key('payment-record'),
            onPressed: _busy ? null : () => _recordPayment(b),
            icon: const Icon(Icons.point_of_sale),
            label: const Text('Record payment'),
          ),
        ),
      if (b.canVoidInvoice)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton(
            key: const Key('invoice-void'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: const BorderSide(color: AppColors.error),
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _busy ? null : () => _voidInvoice(b),
            child: const Text('Void invoice'),
          ),
        ),
      if (b.canPayOnline)
        PayInvoicePanel(
          balance: inv!.balance,
          busy: _busy,
          onPay: (method, {required simulateFailure}) => _payOnline(b, method, simulateFailure: simulateFailure),
        ),
    ];
  }

  List<Widget> _reviewSection(Booking b, UserRole? role) {
    final review = b.review;
    if (review == null && !b.canReview) return const [];
    final isCustomer = role == UserRole.customer;
    if (review == null) {
      return [
        _sectionTitle('Rate your service'),
        AppCard(
          key: const Key('review-prompt'),
          child: Column(
            children: [
              Text(
                'How was your service at ${b.garageName}?',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              StarPicker(value: 0, onChanged: _busy ? (_) {} : (stars) => _review(b, rating: stars)),
              const Text(
                'Your rating helps other drivers choose a garage.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ];
    }
    Widget? footer;
    if (b.canEditReview || b.canReplyReview) {
      footer = Align(
        alignment: Alignment.centerRight,
        child: b.canEditReview
            ? TextButton.icon(
                key: const Key('review-edit'),
                onPressed: _busy ? null : () => _review(b),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit review'),
              )
            : TextButton.icon(
                key: const Key('review-reply'),
                onPressed: _busy ? null : () => _replyToReview(b),
                icon: Icon(review.hasReply ? Icons.edit_outlined : Icons.reply, size: 18),
                label: Text(review.hasReply ? 'Edit reply' : 'Reply'),
              ),
      );
    }
    return [
      _sectionTitle(isCustomer ? 'Your review' : 'Customer review'),
      ReviewTile(review: review, showAuthor: !isCustomer, footer: footer),
    ];
  }

  /// After delivery the customer can set a reminder for the next service
  /// (the service history entry itself is added by the API).
  List<Widget> _nextServiceSection(Booking b, UserRole? role) {
    if (role != UserRole.customer || b.status != BookingStatus.delivered) return const [];
    final vehicle = context.watch<VehiclesController>().vehicles.where((v) => v.id == b.vehicleId).firstOrNull;
    if (vehicle == null) return const [];
    final now = DateTime.now();
    return [
      const SizedBox(height: 16),
      AppCard(
        key: const Key('next-service-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Saved to your service history',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              'Get reminded when ${vehicle.displayName} is due again.',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('next-service-reminder'),
                  onPressed: () => VehicleDetailsScreen.openReminderForm(
                    context,
                    vehicle,
                    initialTitle: b.serviceName,
                    initialDueDate: DateTime(now.year, now.month + 6, now.day),
                  ),
                  icon: const Icon(Icons.add_alert_outlined, size: 18),
                  label: const Text('Set a reminder'),
                ),
                TextButton(
                  key: const Key('next-service-history'),
                  onPressed: () => VehicleDetailsScreen.open(context, vehicle.id),
                  child: const Text('View history'),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _inspectionSection(Booking b, UserRole? role) {
    final report = b.inspection;
    if (report == null && !b.canEditInspection) return const [];
    return [
      _sectionTitle('Inspection report'),
      if (report != null)
        InspectionCard(inspection: report)
      else
        AppCard(
          child: Text(
            role == UserRole.mechanic
                ? 'Inspect the vehicle, then write what you found. The garage prices the repair from your report.'
                : 'Inspect the vehicle, then write what you found. The customer sees the report with your quotation.',
            style: const TextStyle(color: AppColors.muted),
          ),
        ),
      if (b.canEditInspection)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            key: const Key('inspection-edit'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy ? null : () => _open(InspectionFormScreen(booking: b)),
            icon: Icon(report == null ? Icons.fact_check_outlined : Icons.edit_outlined),
            label: Text(report == null ? 'Write inspection report' : 'Edit report'),
          ),
        ),
    ];
  }

  List<Widget> _quotationSection(Booking b, bool isStaff) {
    final latest = b.latestQuotation;
    if (latest == null && !b.canSendQuotation) return const [];
    final older = b.quotations.skip(1).toList();
    final canAnswer = b.respondableQuotationId != null && b.respondableQuotationId == latest?.id;
    final String sendLabel;
    if (latest == null) {
      sendLabel = 'Send quotation';
    } else if (b.status == BookingStatus.approved || b.status == BookingStatus.inProgress) {
      sendLabel = 'Quote extra work';
    } else if (latest.status == QuotationStatus.revisionRequested) {
      sendLabel = 'Send revised quotation';
    } else {
      sendLabel = 'Send a new version';
    }

    return [
      _sectionTitle('Quotation'),
      if (latest != null) QuotationCard(quotation: latest, forCustomer: !isStaff),
      if (latest == null)
        const AppCard(
          child: Text(
            'List the labour, parts and fees. The customer approves the price before you start the repair.',
            style: TextStyle(color: AppColors.muted),
          ),
        ),
      if (canAnswer) ...[
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('quote-approve'),
          onPressed: _busy ? null : () => _answer(b, QuotationAnswer.approve),
          icon: const Icon(Icons.check),
          label: Text('Approve ${formatBdt(latest!.grandTotal)}'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('quote-revise'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _busy ? null : () => _answer(b, QuotationAnswer.revise),
                child: const Text('Ask for changes'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                key: const Key('quote-decline'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _busy ? null : () => _answer(b, QuotationAnswer.reject),
                child: const Text('Decline'),
              ),
            ),
          ],
        ),
      ],
      if (b.canSendQuotation)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: FilledButton.icon(
            key: const Key('quotation-send'),
            onPressed: _busy ? null : () => _open(QuotationBuilderScreen(booking: b)),
            icon: const Icon(Icons.request_quote_outlined),
            label: Text(sendLabel),
          ),
        ),
      if (older.isNotEmpty)
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('quotation-history'),
            tilePadding: EdgeInsets.zero,
            title: Text('Earlier versions (${older.length})'),
            children: [
              for (final q in older)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: QuotationCard(quotation: q, forCustomer: !isStaff),
                ),
            ],
          ),
        ),
    ];
  }

  /// What the header says under the time: tells each side what happens next.
  String _statusLine(Booking b, UserRole? role) {
    final isOwner = role == UserRole.garageOwner;
    if (role == UserRole.mechanic) {
      if (b.canRespondAssignment) return 'Accept or decline this job';
      return switch (b.status) {
        BookingStatus.confirmed => 'Start the inspection when the vehicle arrives',
        BookingStatus.inspection => b.inspection == null ? 'Write the inspection report' : 'Waiting for the quotation',
        BookingStatus.quotationPending => 'Waiting for the customer to approve the price',
        BookingStatus.approved => 'Price approved: start the repair',
        BookingStatus.inProgress => 'Post progress, then mark the work completed',
        _ => b.status.description,
      };
    }
    if (isOwner && b.status == BookingStatus.confirmed && b.mechanic == null) return 'Assign a mechanic to this job';
    if (b.canCreateInvoice) return 'Send the invoice to the customer';
    final inv = b.invoice;
    if (inv != null && inv.status.isOpen && b.status != BookingStatus.cancelled) {
      return isOwner
          ? 'Waiting for ${formatBdt(inv.balance)} from the customer'
          : 'Pay ${formatBdt(inv.balance)} to collect your vehicle';
    }
    if (isOwner && inv?.status == InvoiceStatus.paid && b.status != BookingStatus.delivered) {
      return 'Paid. Hand the vehicle back';
    }
    if (b.canReview) return 'Rate your service';
    if (isOwner && b.review != null && !b.review!.hasReply) return 'The customer left a review: reply to it';
    if (!isOwner && b.respondableQuotationId != null) return 'Review the quotation below and approve it';
    if (isOwner && b.status == BookingStatus.inspection && b.inspection == null) return 'Write the inspection report';
    if (isOwner && b.status == BookingStatus.inspection) return 'Send the quotation to the customer';
    if (!isOwner && b.status == BookingStatus.inspection) return 'The garage is inspecting your vehicle';
    return b.status.description;
  }

  Widget _header(Booking b, UserRole? role) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        border: Border.all(color: AppColors.heroBorder),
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
          Text(_statusLine(b, role), style: const TextStyle(color: Colors.white70)),
        ],
      ),
    );
  }

  Widget _details(Booking b, bool isStaff) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          if (isStaff)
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
          if (b.quotationTotal != null)
            ListTile(
              leading: const Icon(Icons.payments_outlined, color: AppColors.primary),
              title: Text('${formatBdt(b.quotationTotal!)} quoted', key: const Key('booking-price')),
              subtitle: Text(
                b.latestQuotation?.status == QuotationStatus.sent
                    ? (isStaff ? 'Waiting for the customer to approve' : 'Waiting for your approval')
                    : 'Approved quotation',
              ),
            )
          else
            ListTile(
              leading: const Icon(Icons.payments_outlined, color: AppColors.primary),
              title: Text('From ${formatBdt(b.startingPrice)}', key: const Key('booking-price')),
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
            // With an inspection on offer, starting straight away is the
            // secondary choice (for simple jobs at the listed price).
            child: s == BookingStatus.inProgress && b.nextStatuses.contains(BookingStatus.inspection)
                ? FilledButton.tonal(
                    key: Key('booking-action-${s.apiValue}'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                    onPressed: _busy ? null : () => _change(s),
                    child: const Text('Start service at the listed price'),
                  )
                : FilledButton(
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
