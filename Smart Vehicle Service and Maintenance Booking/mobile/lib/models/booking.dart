import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'vehicle.dart';

enum BookingStatus {
  pending('pending', 'Pending', 'Waiting for the garage to confirm', AppColors.accent, Icons.hourglass_top),
  confirmed('confirmed', 'Confirmed', 'Garage confirmed your booking', AppColors.primary, Icons.event_available),
  inspection('inspection', 'Inspection', 'Vehicle is being inspected', AppColors.primary, Icons.search),
  quotationPending('quotation_pending', 'Quotation ready', 'Review the quotation', AppColors.accent, Icons.request_quote),
  approved('approved', 'Approved', 'Quotation approved', AppColors.primary, Icons.thumb_up_alt_outlined),
  inProgress('in_progress', 'In progress', 'Service in progress', Color(0xFF2D6CDF), Icons.build_circle_outlined),
  completed('completed', 'Completed', 'Service completed', Color(0xFF2E7D32), Icons.check_circle_outline),
  readyForPickup('ready_for_pickup', 'Ready for pickup', 'Vehicle ready for pickup', Color(0xFF2E7D32), Icons.local_parking),
  delivered('delivered', 'Delivered', 'Vehicle delivered', Color(0xFF2E7D32), Icons.done_all),
  rejected('rejected', 'Rejected', 'Garage could not take this booking', AppColors.error, Icons.block),
  cancelled('cancelled', 'Cancelled', 'Booking cancelled', AppColors.muted, Icons.cancel_outlined);

  const BookingStatus(this.apiValue, this.label, this.description, this.color, this.icon);

  final String apiValue;
  final String label;
  final String description;
  final Color color;
  final IconData icon;

  /// Still on the schedule (not finished, rejected or cancelled).
  bool get isActive => !const {completed, delivered, rejected, cancelled}.contains(this);

  static BookingStatus fromApi(String? v) =>
      BookingStatus.values.firstWhere((s) => s.apiValue == v, orElse: () => BookingStatus.pending);
}

/// Button text for moving a booking to [target].
String actionLabel(BookingStatus target) => switch (target) {
      BookingStatus.confirmed => 'Accept booking',
      BookingStatus.rejected => 'Reject',
      BookingStatus.inProgress => 'Start service',
      BookingStatus.completed => 'Mark completed',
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
    this.garageArea,
    this.garageAddress,
    this.garagePhone,
    this.customerPhone,
    this.issueDescription,
    this.nextStatuses = const [],
    this.history = const [],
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
  final String customerName;
  final String? customerPhone;
  final String? issueDescription;

  /// Status changes the signed-in user is allowed to make (decided by the API).
  final List<BookingStatus> nextStatuses;
  final List<BookingHistoryEntry> history;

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
      customerName: customer['full_name'] as String? ?? '',
      customerPhone: customer['phone'] as String?,
      nextStatuses: (json['next_statuses'] as List? ?? const [])
          .map((s) => BookingStatus.fromApi(s as String))
          .toList(),
      history: (json['history'] as List? ?? const [])
          .map((h) => BookingHistoryEntry.fromJson(h as Map<String, dynamic>))
          .toList(),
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
