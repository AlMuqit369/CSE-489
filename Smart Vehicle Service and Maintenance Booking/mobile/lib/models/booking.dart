import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'inventory.dart';
import 'invoice.dart';
import 'mechanic.dart';
import 'quotation.dart';
import 'review.dart';
import 'vehicle.dart';

enum BookingStatus {
  pending('pending', 'Pending', 'Waiting for the garage to confirm', AppColors.pending, Icons.hourglass_top),
  confirmed('confirmed', 'Confirmed', 'Garage confirmed your booking', AppColors.primary, Icons.event_available),
  inspection('inspection', 'Inspection', 'Vehicle is being inspected', AppColors.primary, Icons.search),
  quotationPending('quotation_pending', 'Awaiting approval', "Quotation sent, waiting for the customer's approval",
      AppColors.pending, Icons.request_quote),
  approved('approved', 'Approved', 'Quotation approved, repair can start', AppColors.primary, Icons.thumb_up_alt_outlined),
  inProgress('in_progress', 'In progress', 'Service in progress', Color(0xFF2D6CDF), Icons.build_circle_outlined),
  completed('completed', 'Completed', 'Repair work completed', Color(0xFF2E7D32), Icons.check_circle_outline),
  readyForPickup('ready_for_pickup', 'Ready for pickup', 'The vehicle is ready to collect', Color(0xFF2E7D32),
      Icons.local_parking),
  delivered('delivered', 'Delivered', 'Vehicle delivered', Color(0xFF2E7D32), Icons.done_all),
  rejected('rejected', 'Rejected', 'Garage could not take this booking', AppColors.error, Icons.block),
  cancelled('cancelled', 'Cancelled', 'Booking cancelled', AppColors.muted, Icons.cancel_outlined);

  const BookingStatus(this.apiValue, this.label, this.description, this.color, this.icon);

  final String apiValue;
  final String label;
  final String description;
  final Color color;
  final IconData icon;

  /// Not finished yet: a completed repair stays active until the vehicle is
  /// handed back (delivered), rejected or cancelled.
  bool get isActive => !const {delivered, rejected, cancelled}.contains(this);

  static BookingStatus fromApi(String? v) =>
      BookingStatus.values.firstWhere((s) => s.apiValue == v, orElse: () => BookingStatus.pending);
}

/// Button text for moving a booking to [target].
String actionLabel(BookingStatus target) => switch (target) {
      BookingStatus.confirmed => 'Accept booking',
      BookingStatus.inspection => 'Start inspection',
      BookingStatus.rejected => 'Reject',
      BookingStatus.inProgress => 'Start service',
      BookingStatus.completed => 'Mark work completed',
      BookingStatus.readyForPickup => 'Ready for pickup',
      BookingStatus.delivered => 'Mark delivered',
      BookingStatus.cancelled => 'Cancel booking',
      _ => target.label,
    };

class BookingHistoryEntry {
  const BookingHistoryEntry({
    required this.newStatus,
    required this.changedAt,
    this.oldStatus,
    this.note,
    this.changedBy,
  });

  final BookingStatus? oldStatus;
  final BookingStatus newStatus;
  final String? note;
  final String? changedBy;
  final DateTime changedAt;

  factory BookingHistoryEntry.fromJson(Map<String, dynamic> json) => BookingHistoryEntry(
        oldStatus: json['old_status'] == null ? null : BookingStatus.fromApi(json['old_status'] as String),
        newStatus: BookingStatus.fromApi(json['new_status'] as String?),
        note: json['note'] as String?,
        changedBy: json['changed_by'] as String?,
        changedAt: DateTime.tryParse(json['changed_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
      );
}

class Booking {
  const Booking({
    required this.id,
    required this.code,
    required this.status,
    required this.start,
    required this.end,
    required this.serviceName,
    required this.startingPrice,
    required this.garageId,
    required this.garageName,
    required this.vehicleName,
    required this.vehicleRegistration,
    required this.vehicleType,
    required this.customerName,
    this.vehicleId = 0,
    this.garageArea,
    this.garageAddress,
    this.garagePhone,
    this.customerPhone,
    this.issueDescription,
    this.nextStatuses = const [],
    this.history = const [],
    this.quotationTotal,
    this.inspection,
    this.quotations = const [],
    this.canEditInspection = false,
    this.canSendQuotation = false,
    this.respondableQuotationId,
    this.mechanic,
    this.progressPercent,
    this.repairUpdates = const [],
    this.canAssignMechanic = false,
    this.canRespondAssignment = false,
    this.canPostUpdate = false,
    this.invoiceStatus,
    this.invoiceTotal,
    this.invoiceBalance,
    this.invoice,
    this.invoiceDraft,
    this.canCreateInvoice = false,
    this.canVoidInvoice = false,
    this.canRecordPayment = false,
    this.canPayOnline = false,
    this.reviewRating,
    this.review,
    this.canReview = false,
    this.canEditReview = false,
    this.canReplyReview = false,
    this.partsUsed,
    this.canUseParts = false,
    this.canReturnParts = false,
  });

  final int id;
  final String code;
  final BookingStatus status;

  /// Garage-local wall-clock times.
  final DateTime start;
  final DateTime end;
  final String serviceName;
  final double startingPrice;
  final int garageId;
  final String garageName;
  final String? garageArea;
  final String? garageAddress;
  final String? garagePhone;
  final String vehicleName;
  final String vehicleRegistration;
  final VehicleType vehicleType;
  final int vehicleId;
  final String customerName;
  final String? customerPhone;
  final String? issueDescription;

  /// Status changes the signed-in user is allowed to make (decided by the API).
  final List<BookingStatus> nextStatuses;
  final List<BookingHistoryEntry> history;

  /// Total of the latest sent or approved quotation, if any.
  final double? quotationTotal;

  /// Only filled by the details endpoint.
  final Inspection? inspection;

  /// Every quotation version, newest first.
  final List<Quotation> quotations;
  final bool canEditInspection;
  final bool canSendQuotation;

  /// Set when the signed-in customer can approve, revise or decline this quotation.
  final int? respondableQuotationId;

  /// The mechanic on the job (null if none, or they declined).
  final BookingMechanic? mechanic;

  /// Latest progress percentage the garage posted.
  final int? progressPercent;

  /// Progress notes, newest first (details endpoint only).
  final List<RepairUpdate> repairUpdates;
  final bool canAssignMechanic;

  /// The signed-in mechanic was given this job and hasn't answered yet.
  final bool canRespondAssignment;
  final bool canPostUpdate;

  /// Summary of the current invoice (also in the booking list).
  final InvoiceStatus? invoiceStatus;
  final double? invoiceTotal;
  final double? invoiceBalance;

  /// The current invoice with lines and payments (details endpoint only).
  final Invoice? invoice;

  /// Garage owner: what a new invoice starts from.
  final InvoiceDraft? invoiceDraft;
  final bool canCreateInvoice;
  final bool canVoidInvoice;
  final bool canRecordPayment;

  /// Customer: can pay the balance through the sandbox gateway.
  final bool canPayOnline;

  /// Stars the customer gave (also in the booking list), or null.
  final int? reviewRating;

  /// The customer's review with the garage's reply (details endpoint only).
  final Review? review;

  /// Customer: the car is delivered and not reviewed yet.
  final bool canReview;

  /// Customer: still inside the 30-day edit window.
  final bool canEditReview;

  /// Garage owner: can reply to (or change the reply to) the review.
  final bool canReplyReview;

  /// Parts taken from the garage's stock for this job. Null for the customer.
  final List<PartUsage>? partsUsed;
  final bool canUseParts;

  /// Also after the job was cancelled: parts that were not fitted can go back.
  final bool canReturnParts;

  Quotation? get latestQuotation => quotations.isEmpty ? null : quotations.first;

  /// The quotation that currently sets the price (latest approved one).
  Quotation? get approvedQuotation {
    for (final q in quotations) {
      if (q.status == QuotationStatus.approved) return q;
    }
    return null;
  }

  factory Booking.fromJson(Map<String, dynamic> json) {
    final garage = json['garage'] as Map<String, dynamic>;
    final vehicle = json['vehicle'] as Map<String, dynamic>;
    final customer = json['customer'] as Map<String, dynamic>;
    return Booking(
      id: (json['id'] as num).toInt(),
      code: json['booking_code'] as String,
      status: BookingStatus.fromApi(json['status'] as String?),
      // "2026-12-08T10:30" has no zone, so it parses as local time.
      start: DateTime.parse(json['scheduled_start'] as String),
      end: DateTime.parse(json['scheduled_end'] as String),
      serviceName: json['service_name'] as String? ?? '',
      startingPrice: (json['starting_price'] as num).toDouble(),
      issueDescription: json['issue_description'] as String?,
      garageId: (garage['id'] as num).toInt(),
      garageName: garage['name'] as String? ?? '',
      garageArea: garage['area'] as String?,
      garageAddress: garage['address'] as String?,
      garagePhone: garage['business_phone'] as String?,
      vehicleName: '${vehicle['make']} ${vehicle['model']}',
      vehicleRegistration: vehicle['registration_number'] as String? ?? '',
      vehicleType: VehicleType.fromApi(vehicle['vehicle_type'] as String?),
      vehicleId: (vehicle['id'] as num?)?.toInt() ?? 0,
      customerName: customer['full_name'] as String? ?? '',
      customerPhone: customer['phone'] as String?,
      nextStatuses: (json['next_statuses'] as List? ?? const [])
          .map((s) => BookingStatus.fromApi(s as String))
          .toList(),
      history: (json['history'] as List? ?? const [])
          .map((h) => BookingHistoryEntry.fromJson(h as Map<String, dynamic>))
          .toList(),
      quotationTotal: (json['quotation_total'] as num?)?.toDouble(),
      inspection: json['inspection'] == null ? null : Inspection.fromJson(json['inspection'] as Map<String, dynamic>),
      quotations: (json['quotations'] as List? ?? const [])
          .map((q) => Quotation.fromJson(q as Map<String, dynamic>))
          .toList(),
      canEditInspection: json['can_edit_inspection'] as bool? ?? false,
      canSendQuotation: json['can_send_quotation'] as bool? ?? false,
      respondableQuotationId: (json['respondable_quotation_id'] as num?)?.toInt(),
      mechanic: json['mechanic'] == null ? null : BookingMechanic.fromJson(json['mechanic'] as Map<String, dynamic>),
      progressPercent: (json['progress_percent'] as num?)?.toInt(),
      repairUpdates: (json['repair_updates'] as List? ?? const [])
          .map((u) => RepairUpdate.fromJson(u as Map<String, dynamic>))
          .toList(),
      canAssignMechanic: json['can_assign_mechanic'] as bool? ?? false,
      canRespondAssignment: json['can_respond_assignment'] as bool? ?? false,
      canPostUpdate: json['can_post_update'] as bool? ?? false,
      invoiceStatus: InvoiceStatus.fromApi(json['invoice_status'] as String?),
      invoiceTotal: (json['invoice_total'] as num?)?.toDouble(),
      invoiceBalance: (json['invoice_balance'] as num?)?.toDouble(),
      invoice: json['invoice'] == null ? null : Invoice.fromJson(json['invoice'] as Map<String, dynamic>),
      invoiceDraft:
          json['invoice_draft'] == null ? null : InvoiceDraft.fromJson(json['invoice_draft'] as Map<String, dynamic>),
      canCreateInvoice: json['can_create_invoice'] as bool? ?? false,
      canVoidInvoice: json['can_void_invoice'] as bool? ?? false,
      canRecordPayment: json['can_record_payment'] as bool? ?? false,
      canPayOnline: json['can_pay_online'] as bool? ?? false,
      reviewRating: (json['review_rating'] as num?)?.toInt(),
      review: json['review'] == null ? null : Review.fromJson(json['review'] as Map<String, dynamic>),
      canReview: json['can_review'] as bool? ?? false,
      canEditReview: json['can_edit_review'] as bool? ?? false,
      canReplyReview: json['can_reply_review'] as bool? ?? false,
      partsUsed: (json['parts_used'] as List?)?.map((p) => PartUsage.fromJson(p as Map<String, dynamic>)).toList(),
      canUseParts: json['can_use_parts'] as bool? ?? false,
      canReturnParts: json['can_return_parts'] as bool? ?? false,
    );
  }
}

/// A start time offered by the garage on a given day.
class TimeSlot {
  const TimeSlot({required this.time, required this.available, this.reason});

  /// "HH:MM"
  final String time;
  final bool available;

  /// "past" or "full" when not available.
  final String? reason;

  factory TimeSlot.fromJson(Map<String, dynamic> json) => TimeSlot(
        time: json['time'] as String,
        available: json['available'] as bool? ?? false,
        reason: json['reason'] as String?,
      );
}

class BookingRequest {
  const BookingRequest({
    required this.garageId,
    required this.serviceId,
    required this.vehicleId,
    required this.date,
    required this.time,
    this.issueDescription,
  });

  final int garageId;
  final int serviceId;
  final int vehicleId;
  final DateTime date;
  final String time;
  final String? issueDescription;

  Map<String, dynamic> toJson() => {
        'garage_id': garageId,
        'service_id': serviceId,
        'vehicle_id': vehicleId,
        'date': ymd(date),
        'time': time,
        'issue_description': issueDescription?.trim() ?? '',
      };
}

String ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
