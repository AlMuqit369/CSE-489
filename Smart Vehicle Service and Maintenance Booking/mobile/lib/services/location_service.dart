import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../models/geo.dart';

/// Why the phone's location could not be read, in words for the user.
class LocationException implements Exception {
  const LocationException(this.message);

  final String message;

  @override
  String toString() => 'LocationException: $message';
}

/// The device's current position. The app asks for permission only when the
/// user taps something that needs it (e.g. "Near me"), never at start-up.
abstract class LocationService {
  /// Throws [LocationException] if location is off, not allowed or unavailable.
  Future<GeoPoint> current();
}

class DeviceLocationService implements LocationService {
  @override
  Future<GeoPoint> current() async {
    try {
      // The user may leave the permission prompt open; don't wait forever.
      return await _read().timeout(const Duration(seconds: 45));
    } on LocationException {
      rethrow;
    } on TimeoutException {
      throw const LocationException('Could not get your location in time. Try again, or pick it on the map.');
    } on PermissionDeniedException {
      throw const LocationException('Location permission was not given. You can pick your location on the map instead.');
    } catch (_) {
      // Plugin errors differ by platform (and browsers); all mean the same to the user.
      throw const LocationException('Could not read your location. Pick it on the map instead.');
    }
  }

  Future<GeoPoint> _read() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationException('Location is turned off. Turn it on, or pick your location on the map.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied) {
      throw const LocationException('Location permission was not given. You can pick your location on the map instead.');
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationException(
        'Location is blocked for this app. Allow it in the phone settings, or pick your location on the map.',
      );
    }
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      return GeoPoint(p.latitude, p.longitude);
    } on TimeoutException {
      throw const LocationException('Could not get a GPS fix. Try again outside, or pick your location on the map.');
    }
  }
}
