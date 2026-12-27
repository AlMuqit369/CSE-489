import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/state/chat_controller.dart';
import 'package:smart_vehicle_service/state/roadside_controller.dart';
import 'package:smart_vehicle_service/main.dart';
import 'package:smart_vehicle_service/widgets/shop_map.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/services/api_client.dart';
import 'package:smart_vehicle_service/services/auth_api.dart';
import 'package:smart_vehicle_service/services/token_storage.dart';
import 'package:smart_vehicle_service/state/auth_controller.dart';

import 'fakes.dart';

/// In-memory stand-in for the backend.
class FakeAuthApi implements AuthApi {
  final Map<String, ({AppUser user, String password})> _accounts = {};
  int _nextId = 1;
  final List<String> codesSentTo = [];
  static const resetCode = '482913';

  /// New accounts must verify their email with [verifyCode].
  bool verifyEmails = false;
  static const verifyCode = '730154';

  @override
  Future<AuthSession> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  }) async {
    if (_accounts.values.any((a) => a.user.email == email)) {
      throw const ApiException(
        'You already have an account. Try signing in.',
        statusCode: 409,
        fieldErrors: {'email': 'An account with this email already exists.'},
      );
    }
    final user = AppUser(id: _nextId++, fullName: fullName, email: email, phone: phone, role: role, emailVerified: !verifyEmails);
    _accounts['t${user.id}'] = (user: user, password: password);
    return AuthSession(token: 't${user.id}', user: user);
  }

  @override
  Future<AuthSession> login({required String identifier, required String password}) async {
    for (final entry in _accounts.entries) {
      final a = entry.value;
      if ((a.user.email == identifier || a.user.phone == identifier) && a.password == password) {
        return AuthSession(token: entry.key, user: a.user);
      }
    }
    throw const ApiException('Incorrect email/phone or password.', statusCode: 401);
  }

  AppUser _change(String token, {String? email, bool verified = false}) {
    final (:user, :password) = _accounts[token]!;
    final changed = AppUser(
      id: user.id, fullName: user.fullName, email: email ?? user.email, phone: user.phone, role: user.role,
      emailVerified: verified,
    );
    _accounts[token] = (user: changed, password: password);
    return changed;
  }

  @override
  Future<AppUser> sendVerificationCode(String token, {String? email}) async {
    if (email == 'taken@example.com') {
      throw const ApiException('An account with this email already exists.',
          statusCode: 409, fieldErrors: {'email': 'An account with this email already exists.'});
    }
    final user = _change(token, email: email);
    codesSentTo.add(user.email);
    return user;
  }

  @override
  Future<AppUser> verifyEmail(String token, String code) async {
    if (code != verifyCode) {
      throw const ApiException('That code is wrong or has expired.',
          statusCode: 400, fieldErrors: {'code': 'That code is wrong or has expired.'});
    }
    return _change(token, verified: true);
  }

  @override
  Future<void> requestPasswordReset(String identifier) async => codesSentTo.add(identifier.trim());

  @override
  Future<AuthSession> resetPassword({required String identifier, required String code, required String password}) async {
    final entry = _accounts.entries.where((e) => e.value.user.email == identifier.trim()).firstOrNull;
    if (entry == null || code != resetCode) {
      throw const ApiException('That code is wrong or has expired.',
          statusCode: 400, fieldErrors: {'code': 'That code is wrong or has expired.'});
    }
    _accounts[entry.key] = (user: entry.value.user, password: password);
    return AuthSession(token: entry.key, user: entry.value.user);
  }

  @override
  Future<AppUser> currentUser(String token) async {
    final account = _accounts[token];
    if (account == null) throw const ApiException('Session expired', statusCode: 401);
    return account.user;
  }
}

Future<AuthController> pumpApp(WidgetTester tester, {FakeAuthApi? api, TokenStorage? storage}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);

  final auth = AuthController(api: api ?? FakeAuthApi(), storage: storage ?? MemoryTokenStorage());
  await auth.restoreSession();
  await tester.pumpWidget(SmartVehicleApp(
    auth: auth,
    vehicleApi: FakeVehicleApi(),
    garageApi: FakeGarageApi(),
    bookingApi: FakeBookingApi(),
    adminApi: FakeAdminApi(),
    inventoryApi: FakeInventoryApi(),
    productApi: FakeProductApi(),
    photoPicker: FakePhotoPicker(),
    chatApi: FakeChatApi(),
    orderApi: FakeOrderApi(),
    roadsideApi: FakeRoadsideApi(),
    roadsideSettings: const RoadsideSettings.noPolling(),
    chatSettings: const ChatSettings.noPolling(),
    location: FakeLocationService(),
    links: FakeLinks(),
    mapSettings: const MapSettings(showTiles: false),
  ));
  await tester.pumpAndSettle();
  return auth;
}

Future<void> fillRegistration(WidgetTester tester, {String email = 'alex@example.com'}) async {
  await tester.enterText(find.byKey(const Key('register-name')), 'Alex Morgan');
  await tester.enterText(find.byKey(const Key('register-email')), email);
  await tester.enterText(find.byKey(const Key('register-phone')), '01712345678');
  await tester.enterText(find.byKey(const Key('register-password')), 'secret123');
  await tester.enterText(find.byKey(const Key('register-confirm')), 'secret123');
  await tester.ensureVisible(find.byKey(const Key('register-terms')));
  await tester.tap(find.byKey(const Key('register-terms')));
  await tester.pump();
}

Future<void> tapAndSettle(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('starts on the sign-in screen when no one is signed in', (tester) async {
    await pumpApp(tester);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('sign-in shows validation errors for empty fields', (tester) async {
    await pumpApp(tester);
    await tapAndSettle(tester, const Key('signin-submit'));
    expect(find.text('Enter your email or phone number.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
  });

  testWidgets('wrong password shows the server message', (tester) async {
    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('signin-identifier')), 'nobody@example.com');
    await tester.enterText(find.byKey(const Key('signin-password')), 'whatever1');
    await tapAndSettle(tester, const Key('signin-submit'));
    expect(find.text('Incorrect email/phone or password.'), findsOneWidget);
  });

  testWidgets('register -> home -> sign out -> sign in again with phone', (tester) async {
    final auth = await pumpApp(tester);

    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Start managing vehicle care'), findsOneWidget);

    await fillRegistration(tester);
    await tapAndSettle(tester, const Key('register-submit'));

    expect(auth.isSignedIn, isTrue);
    expect(find.byKey(const Key('home-greeting')), findsOneWidget);
    expect(find.textContaining('Alex'), findsWidgets);
    expect(find.text('Customer'), findsOneWidget);

    await tapAndSettle(tester, const Key('home-signout'));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('signin-identifier')), '01712345678');
    await tester.enterText(find.byKey(const Key('signin-password')), 'secret123');
    await tapAndSettle(tester, const Key('signin-submit'));
    expect(find.byKey(const Key('home-greeting')), findsOneWidget);
  });

  testWidgets('registration requires accepting the terms', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('register-name')), 'Alex Morgan');
    await tester.enterText(find.byKey(const Key('register-email')), 'alex@example.com');
    await tester.enterText(find.byKey(const Key('register-phone')), '01712345678');
    await tester.enterText(find.byKey(const Key('register-password')), 'secret123');
    await tester.enterText(find.byKey(const Key('register-confirm')), 'secret123');
    await tapAndSettle(tester, const Key('register-submit'));

    expect(find.text('Please accept the terms to continue.'), findsOneWidget);
    expect(find.text('Start managing vehicle care'), findsOneWidget);
  });

  testWidgets('duplicate email shows the field error from the server', (tester) async {
    final api = FakeAuthApi();
    await api.register(
      fullName: 'Existing User',
      email: 'alex@example.com',
      phone: '01811111111',
      password: 'secret123',
      role: UserRole.customer,
    );
    await pumpApp(tester, api: api);
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();

    await fillRegistration(tester);
    await tapAndSettle(tester, const Key('register-submit'));

    expect(find.text('An account with this email already exists.'), findsOneWidget);
    expect(find.text('Start managing vehicle care'), findsOneWidget);
  });

  testWidgets('new account: verify later from Home, correct the email, enter the code', (tester) async {
    final api = FakeAuthApi()..verifyEmails = true;
    final auth = await pumpApp(tester, api: api);
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    await fillRegistration(tester, email: 'alex@exmaple.com');
    await tapAndSettle(tester, const Key('register-submit'));

    // Asked straight after signing up; it can wait.
    expect(find.textContaining('we sent to alex@exmaple.com'), findsOneWidget);
    await tapAndSettle(tester, const Key('verify-later'));
    expect(find.byKey(const Key('home-greeting')), findsOneWidget);
    await tapAndSettle(tester, const Key('home-verify-email'));

    await tapAndSettle(tester, const Key('verify-submit'));
    expect(find.text('Enter the 6-digit code from the email.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('verify-code')), '111111');
    await tapAndSettle(tester, const Key('verify-submit'));
    expect(find.text('That code is wrong or has expired.'), findsOneWidget);

    await tapAndSettle(tester, const Key('verify-change-email'));
    await tester.enterText(find.byKey(const Key('verify-email')), 'taken@example.com');
    await tapAndSettle(tester, const Key('verify-send-to'));
    expect(find.text('An account with this email already exists.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('verify-email')), 'alex@example.com');
    await tapAndSettle(tester, const Key('verify-send-to'));
    expect(find.textContaining('we sent to alex@example.com'), findsOneWidget);
    await tapAndSettle(tester, const Key('verify-resend'));
    expect(api.codesSentTo, ['alex@example.com', 'alex@example.com']);

    await tester.enterText(find.byKey(const Key('verify-code')), FakeAuthApi.verifyCode);
    await tapAndSettle(tester, const Key('verify-submit'));
    expect(auth.user!.emailVerified, isTrue);
    expect(find.byKey(const Key('verify-submit')), findsNothing);
    expect(find.byKey(const Key('home-signout')), findsOneWidget); // back on Home
    expect(find.text('Email verified. Thank you!'), findsOneWidget);
    expect(find.byKey(const Key('home-verify-email')), findsNothing);
  });

  testWidgets('forgotten password: code by email, new password, signed in', (tester) async {
    final api = FakeAuthApi();
    await api.register(
      fullName: 'Rina Akter',
      email: 'rina@example.com',
      phone: '01911111111',
      password: 'secret123',
      role: UserRole.customer,
    );
    final auth = await pumpApp(tester, api: api);
    await tester.enterText(find.byKey(const Key('signin-identifier')), 'rina@example.com');
    await tapAndSettle(tester, const Key('signin-forgot'));

    // What was typed on the sign-in screen is filled in.
    expect(find.text('rina@example.com'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('forgot-identifier')), 'rina@');
    await tapAndSettle(tester, const Key('forgot-send'));
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('forgot-identifier')), 'rina@example.com');
    await tapAndSettle(tester, const Key('forgot-send'));
    expect(find.text('Set a new password'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reset-code')), '12');
    await tester.enterText(find.byKey(const Key('reset-password')), 'short');
    await tester.enterText(find.byKey(const Key('reset-confirm')), 'other');
    await tapAndSettle(tester, const Key('reset-submit'));
    expect(find.text('Enter the 6-digit code from the email.'), findsOneWidget);
    expect(find.text('Password must be at least 8 characters.'), findsOneWidget);
    expect(find.text('Passwords do not match.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reset-code')), '111111');
    await tester.enterText(find.byKey(const Key('reset-password')), 'newsecret1');
    await tester.enterText(find.byKey(const Key('reset-confirm')), 'newsecret1');
    await tapAndSettle(tester, const Key('reset-submit'));
    expect(find.text('That code is wrong or has expired.'), findsOneWidget);
    expect(auth.isSignedIn, isFalse);

    await tapAndSettle(tester, const Key('reset-resend'));
    expect(api.codesSentTo, ['rina@example.com', 'rina@example.com']);
    await tester.enterText(find.byKey(const Key('reset-code')), FakeAuthApi.resetCode);
    await tapAndSettle(tester, const Key('reset-submit'));
    expect(auth.isSignedIn, isTrue);
    expect(find.byKey(const Key('home-greeting')), findsOneWidget);
    expect(find.textContaining('Password changed'), findsOneWidget);
    await expectLater(api.login(identifier: 'rina@example.com', password: 'secret123'), throwsA(isA<ApiException>()));
    await api.login(identifier: 'rina@example.com', password: 'newsecret1');
  });

  testWidgets('a saved valid token restores the session at start-up', (tester) async {
    final api = FakeAuthApi();
    final storage = MemoryTokenStorage();
    final session = await api.register(
      fullName: 'Rina Akter',
      email: 'rina@example.com',
      phone: '01911111111',
      password: 'secret123',
      role: UserRole.garageOwner,
    );
    await storage.write(session.token);

    await pumpApp(tester, api: api, storage: storage);
    expect(find.byKey(const Key('home-greeting')), findsOneWidget);
    expect(find.text('Garage owner'), findsOneWidget);
  });
}
