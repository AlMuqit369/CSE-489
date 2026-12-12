import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/admin.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/service_request.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 4000);
  await tester.pumpAndSettle();
}

Finder _nav(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  testWidgets('shop asks for a new service, sees the answer and can withdraw', (tester) async {
    final garages = FakeGarageApi(
      mine: const Garage(
        id: 1,
        name: 'Greenline Auto Care',
        businessPhone: '01811111111',
        address: 'House 21, Road 7, Dhanmondi',
        status: GarageStatus.verified,
      ),
    );
    garages.serviceRequestList.add(FakeAdminApi.sampleRequest(800, 'Engine tune-up',
        price: 3000, status: ServiceRequestStatus.rejected, note: 'Please use "Diagnostics" instead'));
    await pumpSignedIn(tester, role: UserRole.garageOwner, garages: garages);
    await _tall(tester);

    await tap(tester, _nav('My garage'));
    await tap(tester, find.byKey(const Key('garage-manage-services')));
    // An earlier request and the admin's reason.
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Admin: Please use "Diagnostics" instead'), findsOneWidget);

    await tap(tester, find.byKey(const Key('service-request-new')));
    await tap(tester, find.byKey(const Key('service-request-send')));
    expect(find.text('Enter the service name.'), findsOneWidget);
    expect(find.text('Enter a price (BDT).'), findsOneWidget);
    // Already in the catalogue.
    await tester.enterText(find.byKey(const Key('service-request-name')), 'car wash');
    await tester.enterText(find.byKey(const Key('service-request-price')), '500');
    await tap(tester, find.byKey(const Key('service-request-send')));
    expect(find.text('"car wash" is already in the list. Tick it under Services & prices.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('service-request-name')), 'Ceramic coating');
    await tester.enterText(find.byKey(const Key('service-request-description')), 'Lasts two years');
    await tester.enterText(find.byKey(const Key('service-request-price')), '15000');
    await tester.enterText(find.byKey(const Key('service-request-minutes')), '480');
    await tap(tester, find.byKey(const Key('service-request-send')));
    expect(find.text('Sent to the admin. You will see the answer here.'), findsOneWidget);
    final sent = garages.serviceRequestList.first;
    expect(sent.name, 'Ceramic coating');
    expect(sent.startingPrice, 15000);
    expect(sent.estimatedMinutes, 480);
    expect(find.text('Waiting for admin'), findsOneWidget);
    expect(find.text('from ৳15,000 · 480 min'), findsOneWidget);

    await tap(tester, find.byKey(Key('service-request-${sent.id}-withdraw')));
    await tap(tester, find.byKey(const Key('reason-confirm')));
    expect(find.text('Withdrawn'), findsOneWidget);
    expect(find.byKey(Key('service-request-${sent.id}-withdraw')), findsNothing);
  });

  testWidgets('admin approves, matches and rejects requested services', (tester) async {
    final admin = FakeAdminApi(
      services: const [
        AdminService(id: 1, name: 'Oil & filter change', isActive: true, garageCount: 2),
        AdminService(id: 2, name: 'Car wash', isActive: true, garageCount: 1),
      ],
      requests: [
        FakeAdminApi.sampleRequest(11, 'Ceramic coating', description: 'Lasts two years'),
        FakeAdminApi.sampleRequest(12, 'Foam wash', price: 900, minutes: 60),
        FakeAdminApi.sampleRequest(13, 'Engine tune-up', price: 3000, minutes: null, garage: 'Metro Motor Works'),
      ],
    );
    await pumpSignedIn(tester, role: UserRole.admin, admin: admin);
    await _tall(tester);

    expect(find.text('3 new services to approve'), findsOneWidget);
    await tap(tester, find.byKey(const Key('admin-service-requests-tile')));
    expect(find.text('3 new services requested by shops'), findsOneWidget);
    expect(find.text('Greenline - Uttara · Uttara'), findsNWidgets(2));

    // 1. Approve as a new catalogue service; the name clashes first, then is tidied.
    await tap(tester, find.byKey(const Key('admin-request-11-approve')));
    expect(find.text('Greenline - Uttara will offer it from ৳15,000 · 480 min.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('approve-name')), 'Car wash');
    await tap(tester, find.byKey(const Key('approve-save')));
    expect(find.text('A service with this name already exists.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('approve-name')), 'Ceramic coating (2 years)');
    await tap(tester, find.byKey(const Key('approve-save')));
    expect(find.text('"Ceramic coating (2 years)" approved; Greenline - Uttara now offers it'), findsOneWidget);
    expect(admin.serviceList.any((s) => s.name == 'Ceramic coating (2 years)'), isTrue);
    expect(find.byKey(const Key('admin-request-11')), findsNothing);
    expect(find.text('2 new services requested by shops'), findsOneWidget);

    // 2. "Foam wash" is just a car wash: match it.
    await tap(tester, find.byKey(const Key('admin-request-12-approve')));
    await tap(tester, find.text('Already listed'));
    await tap(tester, find.byKey(const Key('approve-save')));
    expect(find.text('Choose the service.'), findsOneWidget);
    await tap(tester, find.byKey(const Key('approve-existing')));
    await tap(tester, find.text('Car wash').last);
    await tap(tester, find.byKey(const Key('approve-save')));
    final foam = admin.requestList.firstWhere((r) => r.id == 12);
    expect(foam.status, ServiceRequestStatus.approved);
    expect(foam.serviceName, 'Car wash');
    expect(admin.serviceList.length, 3); // nothing new added

    // 3. Reject needs a reason, which the shop sees.
    await tap(tester, find.byKey(const Key('admin-request-13-reject')));
    await tap(tester, find.byKey(const Key('reason-confirm')));
    expect(find.text('Enter a reason.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Use "Engine repair" instead');
    await tap(tester, find.byKey(const Key('reason-confirm')));
    final tune = admin.requestList.firstWhere((r) => r.id == 13);
    expect(tune.status, ServiceRequestStatus.rejected);
    expect(tune.adminNote, 'Use "Engine repair" instead');
    expect(find.byKey(const Key('admin-requests-heading')), findsNothing);

    // Home no longer asks, and the log has all three.
    await tap(tester, _nav('Home'));
    expect(find.byKey(const Key('admin-service-requests-tile')), findsNothing);
    expect(admin.log.map((e) => e.action).toList(),
        ['service_request_rejected', 'service_request_matched', 'service_request_approved']);
  });
}
