enum UserRole {
  customer('customer', 'Customer'),
  garageOwner('garage_owner', 'Garage owner'),
  mechanic('mechanic', 'Mechanic'),
  admin('admin', 'Admin');

  const UserRole(this.apiValue, this.label);

  /// Value stored in the database / sent to the API.
  final String apiValue;

  /// Human-readable name shown in the app.
  final String label;

  static UserRole fromApi(String? value) =>
      UserRole.values.firstWhere((r) => r.apiValue == value, orElse: () => UserRole.customer);
}

class AppUser {
  const AppUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    this.phone,
    this.createdAt,
    this.emailVerified = true,
  });

  final int id;
  final String fullName;
  final String email;
  final String? phone;
  final UserRole role;
  final DateTime? createdAt;

  /// False until the code emailed at sign-up is entered.
  final bool emailVerified;

  String get firstName => fullName.trim().split(RegExp(r'\s+')).first;

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: (json['id'] as num).toInt(),
      fullName: json['full_name'] as String? ?? '',
      email: json['email'] as String? ?? '',
      phone: json['phone'] as String?,
      role: UserRole.fromApi(json['role'] as String?),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
      emailVerified: json['email_verified'] as bool? ?? true,
    );
  }
}
