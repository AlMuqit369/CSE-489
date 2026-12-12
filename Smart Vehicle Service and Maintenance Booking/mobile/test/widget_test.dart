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
    final user = AppUser(id: _nextId++, fullName: fullName, email: email, phone: phone, role: role);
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
