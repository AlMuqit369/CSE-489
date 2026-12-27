import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// "YYYY-MM-DD" -> that day (local midnight), or null.
DateTime? parseDay(Object? v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(v?.toString() ?? '');
  return m == null ? null : DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// DateTime -> "YYYY-MM-DD".
String dayString(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// How close a reminder is, worked out by the API from the date and mileage.
enum ReminderUrgency {
  overdue('overdue', 'Overdue', AppColors.error, Icons.error_outline),
  soon('soon', 'Soon', AppColors.pending, Icons.schedule),
  planned('planned', 'Planned', AppColors.primary, Icons.event_available_outlined);

  const ReminderUrgency(this.apiValue, this.label, this.color, this.icon);

  final String apiValue;
  final String label;
  final Color color;
  final IconData icon;

  static ReminderUrgency? fromApi(String? v) {
    for (final u in values) {
      if (u.apiValue == v) return u;
    }
    return null;
  }
}

/// Something to do by a date and/or at a mileage, whichever comes first.
class Reminder {
  const Reminder({
    required this.id,
    required this.vehicleId,
    required this.title,
    this.notes,
    this.dueDate,
    this.dueKm,
    this.repeatMonths,
    this.repeatKm,
    this.completed = false,
    this.daysLeft,
    this.kmLeft,
    this.urgency,
    this.completedAt,
    this.completedKm,
  });

  final int id;
  final int vehicleId;
  final String title;
  final String? notes;
  final DateTime? dueDate;
  final int? dueKm;
  final int? repeatMonths;
  final int? repeatKm;
  final bool completed;

  /// Negative when overdue. Null for done reminders or without a date.
  final int? daysLeft;

  /// Km until due (negative when past it). Null without a due mileage or reading.
  final int? kmLeft;

  /// Null for done reminders.
  final ReminderUrgency? urgency;
  final DateTime? completedAt;
  final int? completedKm;

  bool get repeats => repeatMonths != null || repeatKm != null;

  factory Reminder.fromJson(Map<String, dynamic> json) => Reminder(
    id: (json['id'] as num).toInt(),
    vehicleId: (json['vehicle_id'] as num?)?.toInt() ?? 0,
    title: json['title'] as String? ?? '',
    notes: json['notes'] as String?,
    dueDate: parseDay(json['due_date']),
    dueKm: (json['due_odometer_km'] as num?)?.toInt(),
    repeatMonths: (json['repeat_months'] as num?)?.toInt(),
    repeatKm: (json['repeat_km'] as num?)?.toInt(),
    completed: json['status'] == 'completed',
    daysLeft: (json['days_left'] as num?)?.toInt(),
    kmLeft: (json['km_left'] as num?)?.toInt(),
    urgency: ReminderUrgency.fromApi(json['urgency'] as String?),
    completedAt: _time(json['completed_at']),
    completedKm: (json['completed_odometer_km'] as num?)?.toInt(),
  );
}

/// What the customer sends when adding or editing a reminder.
class ReminderInput {
  const ReminderInput({
    required this.title,
    this.dueDate,
    this.dueKm,
    this.repeatMonths,
    this.repeatKm,
    this.notes = '',
  });

  final String title;
  final DateTime? dueDate;
  final int? dueKm;
  final int? repeatMonths;
  final int? repeatKm;
  final String notes;

  Map<String, dynamic> toJson() => {
    'title': title.trim(),
    'due_date': dueDate == null ? null : dayString(dueDate!),
    'due_odometer_km': dueKm,
    'repeat_months': repeatMonths,
    'repeat_km': repeatKm,
    'notes': notes.trim(),
  };
}

/// A vehicle's reminders: active ones (most urgent first) and recently done ones.
class ReminderList {
  const ReminderList({this.active = const [], this.completed = const []});

  final List<Reminder> active;
  final List<Reminder> completed;

  factory ReminderList.fromJson(Map<String, dynamic> json) => ReminderList(
    active: (json['reminders'] as List? ?? const []).map((r) => Reminder.fromJson(r as Map<String, dynamic>)).toList(),
    completed:
        (json['completed'] as List? ?? const []).map((r) => Reminder.fromJson(r as Map<String, dynamic>)).toList(),
  );
}

/// One service in a vehicle's history: from a delivered booking, or logged by
/// the customer (only those can be changed).
class ServiceRecord {
  const ServiceRecord({
    required this.id,
    required this.title,
    required this.serviceDate,
    this.fromBooking = false,
    this.notes,
    this.odometerKm,
    this.cost,
    this.garageName,
    this.warrantyUntil,
    this.underWarranty = false,
    this.bookingId,
    this.bookingCode,
  });

  final int id;
  final String title;
  final DateTime serviceDate;

  /// Recorded by the garage when the booking was delivered.
  final bool fromBooking;
  final String? notes;
  final int? odometerKm;
  final double? cost;
  final String? garageName;
  final DateTime? warrantyUntil;
  final bool underWarranty;
  final int? bookingId;
  final String? bookingCode;

  factory ServiceRecord.fromJson(Map<String, dynamic> json) => ServiceRecord(
    id: (json['id'] as num).toInt(),
    title: json['title'] as String? ?? '',
    serviceDate: parseDay(json['service_date']) ?? DateTime.now(),
    fromBooking: json['source'] == 'booking',
    notes: json['notes'] as String?,
    odometerKm: (json['odometer_km'] as num?)?.toInt(),
    cost: (json['cost'] as num?)?.toDouble(),
    garageName: json['garage_name'] as String?,
    warrantyUntil: parseDay(json['warranty_until']),
    underWarranty: json['under_warranty'] as bool? ?? false,
    bookingId: (json['booking_id'] as num?)?.toInt(),
    bookingCode: json['booking_code'] as String?,
  );
}

/// A service the customer logs themselves.
class ServiceRecordInput {
  const ServiceRecordInput({
    required this.title,
    required this.serviceDate,
    this.odometerKm,
    this.garageName = '',
    this.cost,
    this.warrantyUntil,
    this.notes = '',
  });

  final String title;
  final DateTime serviceDate;
  final int? odometerKm;
  final String garageName;
  final double? cost;
  final DateTime? warrantyUntil;
  final String notes;

  Map<String, dynamic> toJson() => {
    'title': title.trim(),
    'service_date': dayString(serviceDate),
    'odometer_km': odometerKm,
    'garage_name': garageName.trim(),
    'cost': cost,
    'warranty_until': warrantyUntil == null ? null : dayString(warrantyUntil!),
    'notes': notes.trim(),
  };
}

/// Common things to be reminded about, offered as quick picks.
const reminderSuggestions = [
  'Oil change',
  'Tyre rotation',
  'Brake inspection',
  'Battery check',
  'Registration renewal',
  'Insurance renewal',
  'Fitness certificate',
];
