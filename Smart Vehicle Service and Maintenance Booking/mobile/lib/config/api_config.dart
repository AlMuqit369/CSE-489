import 'package:flutter/foundation.dart';

/// Where the app finds the backend API.
///
/// Defaults:
/// * Android emulator -> http://10.0.2.2:3000/api (10.0.2.2 is the emulator's
///   alias for your computer's localhost).
/// * Web / desktop / iOS simulator -> http://localhost:3000/api
///
/// On a real phone, run with your computer's Wi-Fi IP address, e.g.
///   flutter run --dart-define=API_BASE_URL=http://192.168.0.105:3000/api
class ApiConfig {
  ApiConfig._();

  static const String _override = String.fromEnvironment('API_BASE_URL');

  static String get baseUrl {
    if (_override.isNotEmpty) return _override;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:3000/api';
    }
    return 'http://localhost:3000/api';
  }

  static const Duration timeout = Duration(seconds: 15);
}
