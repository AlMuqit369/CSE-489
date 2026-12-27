import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'booking.dart';

/// A mechanic on the garage's staff, as the garage owner sees them.
class Mechanic {
  const Mechanic({
    required this.id,
    required this.fullName,
    required this.email,
    required this.phone,
    this.specialty,
    this.isActive = true,
    this.activeJobs = 0,
    this.completedJobs = 0,
  });

  /// The mechanic's user id (used to assign jobs).
  final int id;
  final String fullName;
  final String email;
  final String phone;
  final String? specialty;
  final bool isActive;

  /// Jobs they are assigned to and not finished yet.
  final int activeJobs;
  final int completedJobs;

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  factory Mechanic.fromJson(Map<String, dynamic> json) => Mechanic(
        id: (json['id'] as num).toInt(),
        fullName: json['full_name'] as String? ?? '',
        email: json['email'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        specialty: json['specialty'] as String?,
        isActive: json['is_active'] as bool? ?? true,
        activeJobs: (json['active_jobs'] as num?)?.toInt() ?? 0,
        completedJobs: (json['completed_jobs'] as num?)?.toInt() ?? 0,
      );
}

/// What the garage owner fills in to create a mechanic account.
class MechanicInput {
  const MechanicInput({
    required this.fullName,
    required this.email,
    required this.phone,
    required this.password,
    this.specialty,
  });

  final String fullName;
  final String email;
  final String phone;
  final String password;
  final String? specialty;

  Map<String, dynamic> toJson() => {
        'full_name': fullName.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'password': password,
        'specialty': specialty?.trim() ?? '',
      };
}

/// Where the booking's mechanic is with the job.
enum AssignmentStatus {
  assigned('assigned', 'Waiting for reply', AppColors.pending),
  accepted('accepted', 'Accepted', AppColors.primary),
  completed('completed', 'Work done', Color(0xFF2E7D32)),
  declined('declined', 'Declined', AppColors.error),
  removed('removed', 'Removed', AppColors.muted);

  const AssignmentStatus(this.apiValue, this.label, this.color);

  final String apiValue;
  final String label;
  final Color color;

  static AssignmentStatus fromApi(String? v) =>
      values.firstWhere((s) => s.apiValue == v, orElse: () => AssignmentStatus.assigned);
}

/// The mechanic currently on a booking (name only: customers never get their contact details).
class BookingMechanic {
  const BookingMechanic({required this.id, required this.fullName, required this.status});

  final int id;
  final String fullName;
  final AssignmentStatus status;

  factory BookingMechanic.fromJson(Map<String, dynamic> json) => BookingMechanic(
        id: (json['id'] as num).toInt(),
        fullName: json['full_name'] as String? ?? '',
        status: AssignmentStatus.fromApi(json['assignment_status'] as String?),
      );
}

/// A progress note posted during the repair.
class RepairUpdate {
  const RepairUpdate({
    required this.message,
    required this.createdAt,
    this.progressPercent,
    this.updatedBy,
    this.status,
  });

  final String message;
  final int? progressPercent;
  final String? updatedBy;

  /// Booking status when it was posted.
  final BookingStatus? status;
  final DateTime createdAt;

  factory RepairUpdate.fromJson(Map<String, dynamic> json) => RepairUpdate(
        message: json['message'] as String? ?? '',
        progressPercent: (json['progress_percent'] as num?)?.toInt(),
        updatedBy: json['updated_by'] as String?,
        status: json['status'] == null ? null : BookingStatus.fromApi(json['status'] as String),
        createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
      );
}
