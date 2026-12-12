import 'geo.dart';
import 'order.dart';
import 'roadside.dart';

/// An entry in the platform's service catalogue (e.g. "Oil & filter change").
class ServiceCategory {
  const ServiceCategory({required this.id, required this.name, this.description});

  final int id;
  final String name;
  final String? description;

  factory ServiceCategory.fromJson(Map<String, dynamic> json) => ServiceCategory(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String? ?? '',
        description: json['description'] as String?,
      );
}

/// A service a garage offers, with its price.
class OfferedService {
  const OfferedService({
    required this.serviceId,
    required this.name,
    required this.startingPrice,
    this.estimatedMinutes,
    this.isAvailable = true,
    this.inCatalogue = true,
  });

  final int serviceId;
  final String name;
  final double startingPrice;
  final int? estimatedMinutes;
  final bool isAvailable;

  /// False when an admin has removed the service from the catalogue.
  /// Customers no longer see it; the garage keeps its price in case it returns.
  final bool inCatalogue;

  factory OfferedService.fromJson(Map<String, dynamic> json) => OfferedService(
        serviceId: (json['service_id'] as num).toInt(),
        name: json['name'] as String? ?? '',
        startingPrice: (json['starting_price'] as num).toDouble(),
        estimatedMinutes: (json['estimated_minutes'] as num?)?.toInt(),
        isAvailable: json['is_available'] as bool? ?? true,
        inCatalogue: json['catalogue_active'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'service_id': serviceId,
        'starting_price': startingPrice,
        'estimated_minutes': estimatedMinutes,
        'is_available': isAvailable,
      };
}

enum GarageStatus {
  pending('pending', 'Pending verification'),
  verified('verified', 'Verified'),
  rejected('rejected', 'Rejected'),
  suspended('suspended', 'Suspended');

  const GarageStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static GarageStatus fromApi(String? v) =>
      GarageStatus.values.firstWhere((s) => s.apiValue == v, orElse: () => GarageStatus.pending);
}

class Garage {
  const Garage({
    required this.id,
    required this.name,
    required this.businessPhone,
    required this.address,
    required this.status,
    this.description,
    this.email,
    this.whatsappNumber,
    this.area,
    this.opensAt,
    this.closesAt,
    this.averageRating = 0,
    this.reviewCount = 0,
    this.statusNote,
    this.services = const [],
    this.location,
    this.distanceKm,
    this.delivery = const DeliveryTerms.none(),
    this.roadside = const RoadsideTerms.none(),
  });

  final int id;
  final String name;
  final String? description;
  final String businessPhone;
  final String? email;
  final String? whatsappNumber;
  final String address;
  final String? area;

  /// "HH:MM" 24-hour, or null if not set.
  final String? opensAt;
  final String? closesAt;
  final GarageStatus status;

  /// The admin's reason when the garage was rejected or suspended.
  final String? statusNote;
  final double averageRating;
  final int reviewCount;
  final List<OfferedService> services;

  /// Where the garage is on the map, or null if the owner hasn't set it.
  final GeoPoint? location;

  /// From the customer's position, when the search was sent one.
  final double? distanceKm;

  /// Home delivery of shop orders.
  final DeliveryTerms delivery;

  /// Going out to cars that broke down.
  final RoadsideTerms roadside;

  String? get distanceLabel => distanceKm == null ? null : '${formatDistance(distanceKm!)} away';

  bool get hasReviews => reviewCount > 0;

  /// "4.5" (one decimal place).
  String get ratingLabel => averageRating.toStringAsFixed(1);

  bool get isVerified => status == GarageStatus.verified;

  /// Lowest starting price among available services, or null.
  double? get fromPrice {
    final prices = services.where((s) => s.isAvailable).map((s) => s.startingPrice);
    return prices.isEmpty ? null : prices.reduce((a, b) => a < b ? a : b);
  }

  String? get openingHoursLabel =>
      opensAt != null && closesAt != null ? '$opensAt – $closesAt' : null;

  /// A copy with [distanceKm] set (kept when details are reloaded without a position).
  Garage withDistance(double? km) => Garage(
    id: id, name: name, businessPhone: businessPhone, address: address, status: status, description: description,
    email: email, whatsappNumber: whatsappNumber, area: area, opensAt: opensAt, closesAt: closesAt,
    averageRating: averageRating, reviewCount: reviewCount, statusNote: statusNote, services: services,
    location: location, distanceKm: km, delivery: delivery, roadside: roadside,
  );

  factory Garage.fromJson(Map<String, dynamic> json) {
    final hours = json['opening_hours'];
    final lat = (json['latitude'] as num?)?.toDouble();
    final lng = (json['longitude'] as num?)?.toDouble();
    return Garage(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      description: json['description'] as String?,
      businessPhone: json['business_phone'] as String? ?? '',
      email: json['email'] as String?,
      whatsappNumber: json['whatsapp_number'] as String?,
      address: json['address'] as String? ?? '',
      area: json['area'] as String?,
      opensAt: hours is Map ? hours['opens_at'] as String? : null,
      closesAt: hours is Map ? hours['closes_at'] as String? : null,
      status: GarageStatus.fromApi(json['status'] as String?),
      averageRating: (json['average_rating'] as num?)?.toDouble() ?? 0,
      reviewCount: (json['review_count'] as num?)?.toInt() ?? 0,
      statusNote: json['status_note'] as String?,
      location: lat == null || lng == null ? null : GeoPoint(lat, lng),
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      delivery: DeliveryTerms.fromJson(json),
      roadside: RoadsideTerms.fromJson(json),
      services: (json['services'] as List? ?? const [])
          .map((s) => OfferedService.fromJson(s as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Data sent when a garage owner saves their profile.
class GarageProfileInput {
  const GarageProfileInput({
    required this.name,
    required this.businessPhone,
    required this.address,
    this.description,
    this.email,
    this.whatsappNumber,
    this.area,
    this.opensAt,
    this.closesAt,
    this.location,
  });

  final String name;
  final String businessPhone;
  final GeoPoint? location;
  final String address;
  final String? description;
  final String? email;
  final String? whatsappNumber;
  final String? area;
  final String? opensAt;
  final String? closesAt;

  Map<String, dynamic> toJson() => {
        'name': name.trim(),
        'description': description?.trim() ?? '',
        'business_phone': businessPhone.trim(),
        'email': email?.trim() ?? '',
        'whatsapp_number': whatsappNumber?.trim() ?? '',
        'address': address.trim(),
        'area': area?.trim() ?? '',
        'opens_at': opensAt ?? '',
        'closes_at': closesAt ?? '',
        'latitude': location?.latitude,
        'longitude': location?.longitude,
      };
}
