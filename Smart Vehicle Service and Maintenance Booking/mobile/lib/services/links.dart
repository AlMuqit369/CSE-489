import 'package:url_launcher/url_launcher.dart';

import '../models/geo.dart';

/// Opens other apps: the map app for directions, WhatsApp and the dialer.
abstract class Links {
  /// Returns false if no app could open [uri].
  Future<bool> open(Uri uri);

  /// Driving directions from the user's position to [to] in Google Maps
  /// (the app if installed, otherwise the website). Free, needs no API key.
  static Uri directions(GeoPoint to) => Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': '${to.latitude},${to.longitude}',
  });

  /// A WhatsApp chat with a Bangladeshi mobile number (01XXXXXXXXX), with
  /// [text] typed in already.
  static Uri whatsApp(String phone, {String? text}) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final international = digits.startsWith('880') ? digits : '88${digits.startsWith('0') ? digits : '0$digits'}';
    return Uri.https('wa.me', '/$international', {'text': ?text});
  }

  static Uri call(String phone) => Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^\d+]'), ''));
}

class DeviceLinks implements Links {
  @override
  Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
