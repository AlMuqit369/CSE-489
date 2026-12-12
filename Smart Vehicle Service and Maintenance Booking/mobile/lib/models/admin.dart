import 'app_user.dart';
import 'garage.dart';

int _int(dynamic v) => (v as num?)?.toInt() ?? 0;

/// Platform totals for the admin's Home tab (GET /api/admin/overview).
class AdminOverview {
  const AdminOverview({
    required this.garagesByStatus,
    required this.usersByRole,
    required this.inactiveUsers,
    required this.totalUsers,
    required this.bookingsTotal,
    required this.bookingsToday,
    required this.bookingsActive,
    required this.bookingsCompleted,
    required this.servicesActive,
    required this.servicesTotal,
    this.pendingServiceRequests = 0,
    this.recentActivity = const [],
  });

  final Map<GarageStatus, int> garagesByStatus;
  final Map<UserRole, int> usersByRole;
  final int inactiveUsers;
  final int totalUsers;
  final int bookingsTotal;
  final int bookingsToday;
  final int bookingsActive;
  final int bookingsCompleted;
  final int servicesActive;
  final int servicesTotal;

  /// New services shops asked for, waiting for an answer.
  final int pendingServiceRequests;
  final List<AuditEntry> recentActivity;

  int garages(GarageStatus s) => garagesByStatus[s] ?? 0;
  int users(UserRole r) => usersByRole[r] ?? 0;

  factory AdminOverview.fromJson(Map<String, dynamic> json) {
    final garages = json['garages'] as Map<String, dynamic>? ?? const {};
    final users = json['users'] as Map<String, dynamic>? ?? const {};
    final bookings = json['bookings'] as Map<String, dynamic>? ?? const {};
    final services = json['services'] as Map<String, dynamic>? ?? const {};
    return AdminOverview(
      garagesByStatus: {for (final s in GarageStatus.values) s: _int(garages[s.apiValue])},
      usersByRole: {for (final r in UserRole.values) r: _int(users[r.apiValue])},
      inactiveUsers: _int(users['inactive']),
      totalUsers: _int(users['total']),
      bookingsTotal: _int(bookings['total']),
      bookingsToday: _int(bookings['today']),
      bookingsActive: _int(bookings['active']),
      bookingsCompleted: _int(bookings['completed']),
      servicesActive: _int(services['active']),
      servicesTotal: _int(services['total']),
      pendingServiceRequests: _int(services['pending_requests']),
      recentActivity: (json['recent_activity'] as List? ?? const [])
          .map((e) => AuditEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// One line of the audit log: who did what to which record.
class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.action,
    required this.targetType,
    required this.createdAt,
    this.targetId,
    this.targetLabel,
    this.note,
    this.actorName,
  });

  final int id;
  final String action;
  final String targetType;
  final int? targetId;
  final String? targetLabel;
  final String? note;
  final String? actorName;
  final DateTime createdAt;

  static const _labels = {
    'garage_verified': 'Garage verified',
    'garage_rejected': 'Garage rejected',
    'garage_suspended': 'Garage suspended',
    'garage_reinstated': 'Garage reinstated',
    'garage_resubmitted': 'Garage sent for review again',
    'user_activated': 'Account activated',
    'user_deactivated': 'Account deactivated',
    'service_created': 'Service added',
    'service_updated': 'Service edited',
    'service_hidden': 'Service hidden',
    'service_enabled': 'Service enabled',
    'service_request_approved': 'New service approved',
    'service_request_matched': 'Service request approved',
    'service_request_rejected': 'Service request rejected',
  };

  /// "Garage verified", or the raw action name for unknown actions.
  String get title => _labels[action] ?? action.replaceAll('_', ' ');

  bool get isNegative => action.endsWith('rejected') || action.endsWith('suspended') ||
      action.endsWith('deactivated') || action.endsWith('hidden');

  factory AuditEntry.fromJson(Map<String, dynamic> json) {
    final actor = json['actor'];
    return AuditEntry(
      id: _int(json['id']),
      action: json['action'] as String? ?? '',
      targetType: json['target_type'] as String? ?? '',
      targetId: (json['target_id'] as num?)?.toInt(),
      targetLabel: json['target_label'] as String?,
      note: json['note'] as String?,
      actorName: actor is Map ? actor['full_name'] as String? : null,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
    );
  }
}

/// A garage as the admin sees it: profile, owner and verification state.
class AdminGarage {
  const AdminGarage({
    required this.garage,
    required this.ownerName,
    required this.ownerEmail,
    this.ownerPhone,
    this.ownerActive = true,
    this.serviceCount = 0,
    this.bookingCount = 0,
    this.createdAt,
    this.verifiedAt,
    this.nextStatuses = const [],
    this.history = const [],
  });

  final Garage garage;
  final String ownerName;
  final String ownerEmail;
  final String? ownerPhone;
  final bool ownerActive;
  final int serviceCount;
  final int bookingCount;
  final DateTime? createdAt;
  final DateTime? verifiedAt;

  /// Status changes the admin may make now (from the API).
  final List<GarageStatus> nextStatuses;

  /// Audit entries for this garage, newest first (details only).
  final List<AuditEntry> history;

  int get id => garage.id;
  GarageStatus get status => garage.status;

  factory AdminGarage.fromJson(Map<String, dynamic> json) {
    final owner = json['owner'] as Map<String, dynamic>? ?? const {};
    return AdminGarage(
      garage: Garage.fromJson(json),
      ownerName: owner['full_name'] as String? ?? '',
      ownerEmail: owner['email'] as String? ?? '',
      ownerPhone: owner['phone'] as String?,
      ownerActive: owner['is_active'] as bool? ?? true,
      serviceCount: _int(json['service_count']),
      bookingCount: _int(json['booking_count']),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal(),
      verifiedAt: DateTime.tryParse(json['verified_at']?.toString() ?? '')?.toLocal(),
      nextStatuses: (json['next_statuses'] as List? ?? const [])
          .map((s) => GarageStatus.fromApi(s as String?))
          .toList(),
      history: (json['history'] as List? ?? const [])
          .map((e) => AuditEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// A user account in the admin's user list.
class AdminUser {
  const AdminUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    required this.isActive,
    this.phone,
    this.createdAt,
  });

  final int id;
  final String fullName;
  final String email;
  final String? phone;
  final UserRole role;
  final bool isActive;
  final DateTime? createdAt;

  AdminUser copyWith({bool? isActive}) => AdminUser(
        id: id,
        fullName: fullName,
        email: email,
        phone: phone,
        role: role,
        isActive: isActive ?? this.isActive,
        createdAt: createdAt,
      );

  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
        id: _int(json['id']),
        fullName: json['full_name'] as String? ?? '',
        email: json['email'] as String? ?? '',
        phone: json['phone'] as String?,
        role: UserRole.fromApi(json['role'] as String?),
        isActive: json['is_active'] as bool? ?? true,
        createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal(),
      );
}

/// A service catalogue entry, including hidden ones (admin view).
class AdminService {
  const AdminService({
    required this.id,
    required this.name,
    required this.isActive,
    this.description,
    this.garageCount = 0,
  });

  final int id;
  final String name;
  final String? description;
  final bool isActive;

  /// How many garages offer this service.
  final int garageCount;

  factory AdminService.fromJson(Map<String, dynamic> json) => AdminService(
        id: _int(json['id']),
        name: json['name'] as String? ?? '',
        description: json['description'] as String?,
        isActive: json['is_active'] as bool? ?? true,
        garageCount: _int(json['garage_count']),
      );
}

/// Data sent when an admin adds or edits a service.
class ServiceInput {
  const ServiceInput({required this.name, this.description, this.isActive = true});

  final String name;
  final String? description;
  final bool isActive;

  Map<String, dynamic> toJson() => {
        'name': name.trim(),
        'description': description?.trim() ?? '',
        'is_active': isActive,
      };
}
