import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/utils/validators.dart';

void main() {
  group('email', () {
    test('accepts a normal address', () => expect(Validators.email('alex@example.com'), isNull));
    test('rejects missing domain', () => expect(Validators.email('alex@'), isNotNull));
    test('rejects empty', () => expect(Validators.email('  '), isNotNull));
  });

  group('phone (Bangladesh)', () {
    test('accepts 01XXXXXXXXX', () => expect(Validators.phone('01712345678'), isNull));
    test('accepts +880 prefix', () => expect(Validators.phone('+8801712345678'), isNull));
    test('accepts spaces and dashes', () => expect(Validators.phone('017-1234 5678'), isNull));
    test('rejects 10 digits', () => expect(Validators.phone('0171234567'), isNotNull));
    test('rejects invalid operator digit', () => expect(Validators.phone('01212345678'), isNotNull));
  });

  group('emailOrPhone', () {
    test('accepts email', () => expect(Validators.emailOrPhone('a@b.co'), isNull));
    test('accepts phone', () => expect(Validators.emailOrPhone('01912345678'), isNull));
    test('rejects junk', () => expect(Validators.emailOrPhone('hello'), isNotNull));
  });

  group('newPassword', () {
    test('accepts letters + digits, 8+ chars', () => expect(Validators.newPassword('secret123'), isNull));
    test('rejects short', () => expect(Validators.newPassword('abc12'), isNotNull));
    test('rejects digits only', () => expect(Validators.newPassword('12345678'), isNotNull));
    test('rejects letters only', () => expect(Validators.newPassword('abcdefgh'), isNotNull));
    test('rejects over 72 chars', () => expect(Validators.newPassword('a1' * 37), isNotNull));
  });

  test('confirmPassword must match', () {
    expect(Validators.confirmPassword('secret123', 'secret123'), isNull);
    expect(Validators.confirmPassword('secret124', 'secret123'), 'Passwords do not match.');
  });

  test('fullName requires at least 2 characters', () {
    expect(Validators.fullName('A'), isNotNull);
    expect(Validators.fullName('Alex Morgan'), isNull);
  });
}
