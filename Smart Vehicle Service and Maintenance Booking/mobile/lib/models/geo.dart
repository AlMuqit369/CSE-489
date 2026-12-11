import 'dart:math' as math;

/// A point on the map (WGS84 degrees).
class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  /// Centre of Dhaka, where the map starts when nothing else is known.
  static const dhaka = GeoPoint(23.7808, 90.4093);

  /// Straight-line distance in km (haversine), like the API's distance_km.
  double distanceTo(GeoPoint other) {
    const r = 6371.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(other.latitude - latitude);
    final dLng = rad(other.longitude - longitude);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(latitude)) * math.cos(rad(other.latitude)) * math.pow(math.sin(dLng / 2), 2);
    return r * 2 * math.asin(math.sqrt(a));
  }

  /// "23.74650, 90.37600"
  String get label => '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  @override
  bool operator ==(Object other) => other is GeoPoint && other.latitude == latitude && other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);
}

/// "190 m" (to 10 m) under 1 km, otherwise "2.5 km" (whole km from 100 km).
String formatDistance(double km) {
  if (km < 0.995) return '${((km * 100).round() * 10).clamp(10, 990)} m';
  if (km < 100) return '${km.toStringAsFixed(1)} km';
  return '${km.round()} km';
}
