DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

enum ServiceRequestStatus {
  pending('pending', 'Waiting for admin'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected'),
  withdrawn('withdrawn', 'Withdrawn');

  const ServiceRequestStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static ServiceRequestStatus fromApi(String? v) => values.firstWhere((s) => s.apiValue == v, orElse: () => pending);
}

/// A shop asking the admin to add a service that is not in the catalogue.
class ServiceRequest {
  const ServiceRequest({
    required this.id,
    required this.name,
    required this.startingPrice,
    required this.status,
    required this.garageId,
    required this.garageName,
    this.description,
    this.estimatedMinutes,
    this.garageArea,
    this.garageVerified = true,
    this.requestedBy,
    this.serviceId,
    this.serviceName,
    this.adminNote,
    this.reviewedBy,
    this.reviewedAt,
    this.createdAt,
  });

  final int id;
  final String name;
  final String? description;
  final double startingPrice;
  final int? estimatedMinutes;
  final ServiceRequestStatus status;
  final int garageId;
  final String garageName;
  final String? garageArea;

  /// False while the shop itself is still waiting for verification.
  final bool garageVerified;
  final String? requestedBy;

  /// The catalogue service it became (approved).
  final int? serviceId;
  final String? serviceName;

  /// Why it was rejected, or a note with the approval.
  final String? adminNote;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  factory ServiceRequest.fromJson(Map<String, dynamic> json) {
    final g = json['garage'] as Map<String, dynamic>? ?? const {};
    final s = json['service'] as Map<String, dynamic>?;
    return ServiceRequest(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      description: json['description'] as String?,
      startingPrice: (json['starting_price'] as num?)?.toDouble() ?? 0,
      estimatedMinutes: (json['estimated_minutes'] as num?)?.toInt(),
      status: ServiceRequestStatus.fromApi(json['status'] as String?),
      garageId: (g['id'] as num?)?.toInt() ?? 0,
      garageName: g['name'] as String? ?? '',
      garageArea: g['area'] as String?,
      garageVerified: (g['status'] ?? 'verified') == 'verified',
      requestedBy: json['requested_by'] as String?,
      serviceId: (s?['id'] as num?)?.toInt(),
      serviceName: s?['name'] as String?,
      adminNote: json['admin_note'] as String?,
      reviewedBy: json['reviewed_by'] as String?,
      reviewedAt: _time(json['reviewed_at']),
      createdAt: _time(json['created_at']),
    );
  }
}

/// What a shop sends to ask for a new service.
class ServiceRequestInput {
  const ServiceRequestInput({required this.name, required this.startingPrice, this.description, this.estimatedMinutes});

  final String name;
  final String? description;
  final double startingPrice;
  final int? estimatedMinutes;

  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    if ((description ?? '').trim().isNotEmpty) 'description': description!.trim(),
    'starting_price': startingPrice,
    'estimated_minutes': ?estimatedMinutes,
  };
}

/// How an admin approves a request: as a new catalogue service (name and
/// description, maybe tidied) or as one that is already in the catalogue.
class ServiceApproval {
  const ServiceApproval.asNew({required String this.name, this.description, this.note}) : existingServiceId = null;

  const ServiceApproval.asExisting(int this.existingServiceId, {this.note}) : name = null, description = null;

  final String? name;
  final String? description;
  final int? existingServiceId;
  final String? note;

  Map<String, dynamic> toJson() => existingServiceId != null
      ? {'service_id': existingServiceId, if ((note ?? '').trim().isNotEmpty) 'note': note!.trim()}
      : {
          'name': name!.trim(),
          'description': (description ?? '').trim(),
          if ((note ?? '').trim().isNotEmpty) 'note': note!.trim(),
        };
}
