import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../services/api_client.dart';
import '../services/auth_api.dart';
import '../services/token_storage.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

/// Holds who is signed in. Screens listen to it through Provider.
class AuthController extends ChangeNotifier {
  AuthController({required AuthApi api, required TokenStorage storage})
      // ignore: prefer_initializing_formals
      : _api = api,
        // ignore: prefer_initializing_formals
        _storage = storage;

  final AuthApi _api;
  final TokenStorage _storage;

  AuthStatus _status = AuthStatus.unknown;
  AppUser? _user;
  String? _token;

  AuthStatus get status => _status;
  AppUser? get user => _user;
  String? get token => _token;
  bool get isSignedIn => _status == AuthStatus.authenticated;

  /// Called at start-up: re-uses a saved token if it is still valid.
  Future<void> restoreSession() async {
    try {
      final saved = await _storage.read();
      if (saved == null) {
        _setSignedOut();
        return;
      }
      final user = await _api.currentUser(saved);
      _setSignedIn(saved, user);
    } on ApiException catch (e) {
      // Only forget the token if the server rejected it; if we are offline
      // the user can simply sign in again once connected.
      if (e.isUnauthorized) await _storage.clear();
      _setSignedOut();
    } catch (_) {
      // Unreadable storage etc. - never leave the app stuck on the splash.
      _setSignedOut();
    }
  }

  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> login({required String identifier, required String password}) async {
    final session = await _api.login(identifier: identifier, password: password);
    await _storage.write(session.token);
    _setSignedIn(session.token, session.user);
  }

  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  }) async {
    final session = await _api.register(
      fullName: fullName,
      email: email,
      phone: phone,
      password: password,
      role: role,
    );
    await _storage.write(session.token);
    _setSignedIn(session.token, session.user);
  }

  Future<void> logout() async {
    await _storage.clear();
    _setSignedOut();
  }

  void _setSignedIn(String token, AppUser user) {
    _token = token;
    _user = user;
    _status = AuthStatus.authenticated;
    notifyListeners();
  }

  void _setSignedOut() {
    _token = null;
    _user = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}
