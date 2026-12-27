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

  /// Emails a new verification code, first correcting the address to [email] if given.
  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> sendVerificationCode({String? email}) => _updateUser((token) => _api.sendVerificationCode(token, email: email));

  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> verifyEmail(String code) => _updateUser((token) => _api.verifyEmail(token, code));

  Future<void> _updateUser(Future<AppUser> Function(String token) request) async {
    final token = _token;
    if (token == null) return;
    try {
      final user = await request(token);
      if (_token == token) _setSignedIn(token, user);
    } on ApiException catch (e) {
      if (e.isUnauthorized && _token == token) await logout();
      rethrow;
    }
  }

  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> requestPasswordReset(String identifier) => _api.requestPasswordReset(identifier);

  /// Sets a new password with the emailed code, then signs in with it.
  /// Throws [ApiException] with a user-facing message on failure.
  Future<void> resetPassword({required String identifier, required String code, required String password}) async {
    final session = await _api.resetPassword(identifier: identifier, code: code, password: password);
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
