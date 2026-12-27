import '../models/app_user.dart';
import 'api_client.dart';

/// Result of a successful sign-in or registration.
class AuthSession {
  const AuthSession({required this.token, required this.user});

  final String token;
  final AppUser user;
}

/// Auth operations the app needs. Tests swap in a fake implementation.
abstract class AuthApi {
  Future<AuthSession> login({required String identifier, required String password});

  Future<AuthSession> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  });

  Future<AppUser> currentUser(String token);

  /// Emails a 6-digit code if the account exists (the answer is the same if not).
  Future<void> requestPasswordReset(String identifier);

  /// Emails a new code to verify the address, first correcting it to [email] if given.
  Future<AppUser> sendVerificationCode(String token, {String? email});

  /// Verifies the address with the emailed code.
  Future<AppUser> verifyEmail(String token, String code);

  /// Sets a new password with the emailed code and signs in.
  Future<AuthSession> resetPassword({required String identifier, required String code, required String password});
}

/// Talks to the Express backend (backend/src/routes/auth.js).
class HttpAuthApi implements AuthApi {
  HttpAuthApi(this._client);

  final ApiClient _client;

  @override
  Future<AuthSession> login({required String identifier, required String password}) async {
    final data = await _client.post('/auth/login', {
      'identifier': identifier.trim(),
      'password': password,
    });
    return _session(data);
  }

  @override
  Future<AuthSession> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  }) async {
    final data = await _client.post('/auth/register', {
      'full_name': fullName.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'password': password,
      'role': role.apiValue,
    });
    return _session(data);
  }

  @override
  Future<AppUser> currentUser(String token) async {
    final data = await _client.get('/auth/me', token: token);
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  @override
  Future<void> requestPasswordReset(String identifier) =>
      _client.post('/auth/forgot-password', {'identifier': identifier.trim()});

  @override
  Future<AuthSession> resetPassword({
    required String identifier,
    required String code,
    required String password,
  }) async => _session(await _client.post('/auth/reset-password', {
    'identifier': identifier.trim(),
    'code': code,
    'password': password,
  }));

  @override
  Future<AppUser> sendVerificationCode(String token, {String? email}) async {
    final data = await _client.post('/auth/verify-email/send', {'email': ?email?.trim()}, token: token);
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  @override
  Future<AppUser> verifyEmail(String token, String code) async {
    final data = await _client.post('/auth/verify-email', {'code': code}, token: token);
    return AppUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  AuthSession _session(Map<String, dynamic> data) => AuthSession(
        token: data['token'] as String,
        user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
      );
}
