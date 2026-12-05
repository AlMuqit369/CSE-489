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

  AuthSession _session(Map<String, dynamic> data) => AuthSession(
        token: data['token'] as String,
        user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
      );
}
