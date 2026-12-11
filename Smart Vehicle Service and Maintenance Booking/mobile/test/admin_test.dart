import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/admin.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/garage.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

FakeAdminApi sampleAdmin() => FakeAdminApi(
      garages: [
        FakeAdminApi.sampleGarage(id: 1, name: 'Metro Motor Works', area: 'Mohammadpur'),
        FakeAdminApi.sampleGarage(id: 2, name: 'Greenline Auto Care', status: GarageStatus.verified),
      ],
      users: const [
        // id 1 is the signed-in admin (the first account the fake auth API creates).
        AdminUser(id: 1, fullName: 'Alex Morgan', email: 'alex@example.com', role: UserRole.admin, isActive: true),
        AdminUser(id: 7, fullName: 'Karim Ahmed', email: 'karim@example.com', role: UserRole.customer, isActive: true),
        AdminUser(id: 8, fullName: 'Rahim Uddin', email: 'rahim@example.com', role: UserRole.garageOwner, isActive: true),
      ],
      services: const [
        AdminService(id: 1, name: 'Oil & filter change', isActive: true, garageCount: 2),
        AdminService(id: 2, name: 'Car wash', isActive: true, garageCount: 1),
      ],
    );

void main() {
  group('Admin panel', () {
    testWidgets('admin sees the admin tabs and what needs attention', (tester) async {
      await pumpSignedIn(tester, role: UserRole.admin, admin: sampleAdmin());

      for (final tab in ['Home', 'Garages', 'Users', 'Services']) {
        expect(find.text(tab), findsOneWidget);
      }
      expect(find.text('Vehicles'), findsNothing);
      expect(find.text('Bookings'), findsNothing);
      expect(find.text('1 garage waiting for verification'), findsOneWidget);
      expect(find.text('Verified garages'), findsOneWidget);
      expect(find.text('Bookings today'), findsOneWidget);
    });

    testWidgets('verify a pending garage from the queue', (tester) async {
      final admin = sampleAdmin();
      await pumpSignedIn(tester, role: UserRole.admin, admin: admin);

      // The Home tile jumps to the verification queue (pending by default).
      await tap(tester, find.byKey(const Key('admin-pending-tile')));
      expect(find.text('Garage verification'), findsOneWidget);
      expect(find.text('Metro Motor Works'), findsOneWidget);
      expect(find.text('Greenline Auto Care'), findsNothing); // already verified

      await tap(tester, find.byKey(const Key('admin-garage-1')));
      expect(find.text('Garage review'), findsOneWidget);
      expect(find.byKey(const Key('admin-suspend')), findsNothing); // not possible while pending

      await tap(tester, find.byKey(const Key('admin-verify')));
      expect(find.text('Verify Metro Motor Works?'), findsOneWidget);
      await tap(tester, find.byKey(const Key('reason-confirm')));

      expect(admin.garageList.first.status, GarageStatus.verified);
      expect(find.text('Garage verified'), findsWidgets); // snack bar and history entry
      expect(find.byKey(const Key('admin-suspend')), findsOneWidget); // next possible action

      await tap(tester, find.byTooltip('Back'));
      expect(find.text('No garages waiting'), findsOneWidget);

      await tap(tester, find.text('Home'));
      expect(find.text('No garages waiting'), findsOneWidget);
      expect(find.text('Garage verified: Metro Motor Works'), findsOneWidget); // recent activity
    });

    testWidgets('rejecting a garage needs a reason', (tester) async {
      final admin = sampleAdmin();
      await pumpSignedIn(tester, role: UserRole.admin, admin: admin);

      await tap(tester, find.text('Garages'));
      await tap(tester, find.byKey(const Key('admin-garage-1')));
      await tap(tester, find.byKey(const Key('admin-reject')));

      await tap(tester, find.byKey(const Key('reason-confirm')));
      expect(find.text('Enter a reason.'), findsOneWidget);
      expect(admin.garageList.first.status, GarageStatus.pending);

      await tester.enterText(find.byKey(const Key('reason-field')), 'Phone number does not answer.');
      await tap(tester, find.byKey(const Key('reason-confirm')));

      expect(admin.garageList.first.status, GarageStatus.rejected);
      expect(find.text('Reason: Phone number does not answer.'), findsOneWidget);
      expect(find.byKey(const Key('admin-verify')), findsOneWidget); // can still be verified later
    });

    testWidgets('deactivate and reactivate a user', (tester) async {
      final admin = sampleAdmin();
      await pumpSignedIn(tester, role: UserRole.admin, admin: admin);

      await tap(tester, find.text('Users'));
      expect(find.text('Karim Ahmed'), findsOneWidget);
      // Admin accounts (here: yourself) can't be switched off.
      final own = tester.widget<Switch>(find.byKey(const Key('admin-user-1-switch')));
      expect(own.onChanged, isNull);

      await tap(tester, find.byKey(const Key('admin-user-7-switch')));
      expect(find.text('Deactivate Karim Ahmed?'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('reason-field')), 'Fake bookings.');
      await tap(tester, find.byKey(const Key('reason-confirm')));

      expect(admin.userList.firstWhere((u) => u.id == 7).isActive, isFalse);
      expect(find.text('Deactivated'), findsWidgets); // pill (and the filter chip)

      // The last filter chip is off-screen until the chip row is scrolled.
      final deactivatedChip = find.widgetWithText(ChoiceChip, 'Deactivated');
      await tester.dragUntilVisible(
        deactivatedChip,
        find.descendant(of: find.byKey(const Key('admin-user-filters')), matching: find.byType(ListView)),
        const Offset(-150, 0),
      );
      await tap(tester, deactivatedChip);
      expect(find.text('Karim Ahmed'), findsOneWidget);
      expect(find.text('Rahim Uddin'), findsNothing);

      // Activating needs no reason.
      await tap(tester, find.byKey(const Key('admin-user-7-switch')));
      await tap(tester, find.byKey(const Key('reason-confirm')));
      expect(admin.userList.firstWhere((u) => u.id == 7).isActive, isTrue);
      expect(find.text('Karim Ahmed'), findsNothing); // no longer matches the filter
    });

    testWidgets('add, rename and hide a catalogue service', (tester) async {
      final admin = sampleAdmin();
      await pumpSignedIn(tester, role: UserRole.admin, admin: admin);

      await tap(tester, find.text('Services'));
      expect(find.text('2 of 2 services visible to garages and customers'), findsOneWidget);

      await tap(tester, find.byKey(const Key('admin-add-service')));
      await tester.enterText(find.byKey(const Key('service-name')), 'Car wash');
      await tap(tester, find.byKey(const Key('service-save')));
      expect(find.text('A service with this name already exists.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('service-name')), 'Paint & body work');
      await tap(tester, find.byKey(const Key('service-save')));
      expect(find.text('Paint & body work'), findsOneWidget);
      expect(find.text('3 of 3 services visible to garages and customers'), findsOneWidget);

      await tap(tester, find.byKey(const Key('admin-service-2')));
      await tester.enterText(find.byKey(const Key('service-name')), 'Car wash & valet');
      await tap(tester, find.byKey(const Key('service-save')));
      expect(find.text('Car wash & valet'), findsOneWidget);

      await tap(tester, find.byKey(const Key('admin-service-2-switch')));
      expect(find.text('Hide "Car wash & valet"?'), findsOneWidget);
      await tap(tester, find.byKey(const Key('reason-confirm')));
      expect(admin.serviceList.firstWhere((s) => s.id == 2).isActive, isFalse);
      expect(find.text('Offered by 1 garage · Hidden'), findsOneWidget);
    });

    testWidgets('activity log lists admin actions', (tester) async {
      final admin = sampleAdmin();
      await admin.setGarageStatus(1, GarageStatus.rejected, note: 'Wrong address');
      await admin.setUserActive(7, false, note: 'Spam');
      await pumpSignedIn(tester, role: UserRole.admin, admin: admin);

      await tap(tester, find.byKey(const Key('admin-activity-all')));
      expect(find.text('Activity log'), findsOneWidget);
      expect(find.text('Garage rejected: Metro Motor Works'), findsOneWidget);
      expect(find.text('Account deactivated: Karim Ahmed'), findsOneWidget);

      await tap(tester, find.widgetWithText(ChoiceChip, 'Users'));
      expect(find.text('Garage rejected: Metro Motor Works'), findsNothing);
      expect(find.text('Account deactivated: Karim Ahmed'), findsOneWidget);
    });
  });

  group('Garage owner sees verification status', () {
    Garage ownGarage(GarageStatus status, {String? note}) => Garage(
          id: 99,
          name: 'Metro Motor Works',
          businessPhone: '01812345678',
          address: 'Ring Road',
          status: status,
          statusNote: note,
          services: const [
            OfferedService(serviceId: 1, name: 'Oil & filter change', startingPrice: 2500),
            OfferedService(serviceId: 9, name: 'Old service', startingPrice: 900, inCatalogue: false),
          ],
        );

    testWidgets('pending garage explains it is not visible yet', (tester) async {
      await pumpSignedIn(tester, role: UserRole.garageOwner, garages: FakeGarageApi(mine: ownGarage(GarageStatus.pending)));
      await tap(tester, find.text('My garage'));
      expect(find.textContaining("Customers can't find or book your garage"), findsOneWidget);
    });

    testWidgets('rejected garage shows the admin reason', (tester) async {
      await pumpSignedIn(
        tester,
        role: UserRole.garageOwner,
        garages: FakeGarageApi(mine: ownGarage(GarageStatus.rejected, note: 'Phone does not answer.')),
      );
      await tap(tester, find.text('My garage'));
      expect(find.textContaining('Reason: Phone does not answer.'), findsOneWidget);
      expect(find.textContaining('send it for review again'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Removed from the catalogue by an admin'), 300);
      expect(find.text('Removed from the catalogue by an admin'), findsOneWidget);
    });

    testWidgets('saving services keeps a service the admin removed', (tester) async {
      final api = FakeGarageApi(mine: ownGarage(GarageStatus.verified));
      await pumpSignedIn(tester, role: UserRole.garageOwner, garages: api);
      await tap(tester, find.text('My garage'));
      await tap(tester, find.byKey(const Key('garage-manage-services')));
      await tap(tester, find.byKey(const Key('services-save')));
      expect(api.mine!.services.map((s) => s.serviceId), containsAll([1, 9]));
    });
  });
}
