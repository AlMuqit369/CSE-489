import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/state/chat_controller.dart';
import 'package:smart_vehicle_service/state/roadside_controller.dart';
import 'package:smart_vehicle_service/main.dart';
import 'package:smart_vehicle_service/widgets/shop_map.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/geo.dart';
import 'package:smart_vehicle_service/models/vehicle.dart';
import 'package:smart_vehicle_service/services/token_storage.dart';
import 'package:smart_vehicle_service/state/auth_controller.dart';
import 'package:smart_vehicle_service/widgets/common.dart';

import 'fakes.dart';
import 'widget_test.dart' show FakeAuthApi;

Future<void> pumpSignedIn(
  WidgetTester tester, {
  required UserRole role,
  FakeVehicleApi? vehicles,
  FakeGarageApi? garages,
  FakeBookingApi? bookings,
  FakeAdminApi? admin,
  FakeInventoryApi? inventory,
  FakeLocationService? location,
  FakeLinks? links,
  FakeProductApi? products,
  FakePhotoPicker? photos,
  FakeChatApi? chats,
  FakeOrderApi? orders,
  FakeRoadsideApi? roadside,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);

  final authApi = FakeAuthApi();
  final storage = MemoryTokenStorage();
  final session = await authApi.register(
    fullName: 'Alex Morgan',
    email: 'alex@example.com',
    phone: '01712345678',
    password: 'secret123',
    role: role,
  );
  await storage.write(session.token);
  final auth = AuthController(api: authApi, storage: storage);
  await auth.restoreSession();

  await tester.pumpWidget(SmartVehicleApp(
    auth: auth,
    vehicleApi: vehicles ?? FakeVehicleApi(),
    garageApi: garages ?? FakeGarageApi(),
    bookingApi: bookings ?? FakeBookingApi(),
    adminApi: admin ?? FakeAdminApi(),
    inventoryApi: inventory ?? FakeInventoryApi(),
    productApi: products ?? FakeProductApi(),
    photoPicker: photos ?? FakePhotoPicker(),
    chatApi: chats ?? FakeChatApi(),
    orderApi: orders ?? FakeOrderApi(shopSide: role == UserRole.garageOwner),
    roadsideApi: roadside ?? FakeRoadsideApi(shopSide: role == UserRole.garageOwner),
    roadsideSettings: const RoadsideSettings.noPolling(),
    chatSettings: const ChatSettings.noPolling(),
    location: location ?? FakeLocationService(),
    links: links ?? FakeLinks(),
    mapSettings: const MapSettings(showTiles: false),
  ));
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle(); // let the scroll take effect before tapping
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('formatBdt adds thousands separators', () {
    expect(formatBdt(1200), '৳1,200');
    expect(formatBdt(1250.5), '৳1,250.50');
    expect(formatBdt(999), '৳999');
    expect(formatKm(42650), '42,650 km');
  });

  group('My Vehicles', () {
    testWidgets('customer sees Home, Garages and Vehicles tabs', (tester) async {
      await pumpSignedIn(tester, role: UserRole.customer);
      expect(find.text('Garages'), findsOneWidget);
      expect(find.text('Vehicles'), findsOneWidget);
      expect(find.text('No vehicle added yet'), findsOneWidget);
    });

    testWidgets('add, edit and remove a vehicle', (tester) async {
      final api = FakeVehicleApi();
      await pumpSignedIn(tester, role: UserRole.customer, vehicles: api);

      await tap(tester, find.text('Vehicles'));
      expect(find.text('No vehicles yet'), findsOneWidget);

      // Add — first try with empty fields to see validation.
      await tap(tester, find.widgetWithText(FilledButton, 'Add vehicle'));
      await tap(tester, find.byKey(const Key('vehicle-save')));
      expect(find.text('Enter the registration number.'), findsOneWidget);
      expect(find.text('Enter the make.'), findsOneWidget);

      await tap(tester, find.byKey(const Key('vehicle-type-suv')));
      await tester.enterText(find.byKey(const Key('vehicle-registration')), 'dhaka metro ga 11-2345');
      await tester.enterText(find.byKey(const Key('vehicle-make')), 'Toyota');
      await tester.enterText(find.byKey(const Key('vehicle-model')), 'Corolla');
      await tester.enterText(find.byKey(const Key('vehicle-year')), '2019');
      await tester.enterText(find.byKey(const Key('vehicle-mileage')), '42650');
      await tap(tester, find.byKey(const Key('vehicle-save')));

      expect(api.vehicles, hasLength(1));
      expect(find.text('Toyota Corolla'), findsWidgets);
      expect(find.text('DHAKA METRO GA 11-2345'), findsOneWidget);
      expect(find.text('42,650 km'), findsOneWidget);
      expect(find.text('2019 · SUV'), findsOneWidget);

      // Edit mileage.
      await tap(tester, find.byTooltip('Vehicle options'));
      await tap(tester, find.text('Edit'));
      expect(find.text('Edit vehicle'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('vehicle-mileage')), '45000');
      await tap(tester, find.byKey(const Key('vehicle-save')));
      expect(find.text('45,000 km'), findsOneWidget);

      // Home card shows the vehicle too.
      await tap(tester, find.text('Home'));
      expect(find.descendant(of: find.byKey(const Key('home-vehicle-card')), matching: find.text('Toyota Corolla')),
          findsOneWidget);

      // Remove.
      await tap(tester, find.text('Vehicles'));
      await tap(tester, find.byTooltip('Vehicle options'));
      await tap(tester, find.text('Remove'));
      await tap(tester, find.widgetWithText(FilledButton, 'Remove'));
      expect(api.vehicles, isEmpty);
      expect(find.text('No vehicles yet'), findsOneWidget);
    });

    testWidgets('duplicate registration shows the server field error', (tester) async {
      final api = FakeVehicleApi();
      await api.create(const VehicleInput(
        registrationNumber: 'GA-1234',
        make: 'Toyota',
        model: 'Axio',
        type: VehicleType.sedan,
      ));
      await pumpSignedIn(tester, role: UserRole.customer, vehicles: api);
      await tap(tester, find.text('Vehicles'));

      await tap(tester, find.byKey(const Key('vehicles-add')));
      await tester.enterText(find.byKey(const Key('vehicle-registration')), 'ga-1234');
      await tester.enterText(find.byKey(const Key('vehicle-make')), 'Honda');
      await tester.enterText(find.byKey(const Key('vehicle-model')), 'Civic');
      await tap(tester, find.byKey(const Key('vehicle-save')));

      expect(find.text('This registration number is already registered.'), findsOneWidget);
      expect(find.text('Add vehicle'), findsWidgets); // still on the form
      expect(api.vehicles, hasLength(1));
    });
  });

  group('Garage profile & discovery', () {
    testWidgets('garage owner creates a profile and adds priced services', (tester) async {
      final garages = FakeGarageApi();
      await pumpSignedIn(tester, role: UserRole.garageOwner, garages: garages);

      expect(find.text('Vehicles'), findsNothing);
      await tap(tester, find.text('My garage'));
      await tap(tester, find.widgetWithText(FilledButton, 'Create garage profile'));

      await tester.enterText(find.byKey(const Key('garage-name')), 'Greenline Auto Care');
      await tester.enterText(find.byKey(const Key('garage-business_phone')), '01812345678');
      await tester.enterText(find.byKey(const Key('garage-address')), 'House 21, Road 7, Dhanmondi');
      await tester.enterText(find.byKey(const Key('garage-area')), 'Dhanmondi');
      await tap(tester, find.byKey(const Key('garage-save')));
      expect(find.text('Pin the garage on the map.'), findsOneWidget); // a new garage needs its location
      expect(garages.mine, isNull);

      await tap(tester, find.byKey(const Key('garage-set-location')));
      await tap(tester, find.byKey(const Key('picker-my-location')));
      await tap(tester, find.byKey(const Key('picker-confirm')));
      expect(find.text('Pinned at 23.78080, 90.40930'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const Key('garage-save')), 300, scrollable: find.byType(Scrollable).first);
      await tap(tester, find.byKey(const Key('garage-save')));

      expect(garages.mine?.name, 'Greenline Auto Care');
      expect(garages.mine?.location, GeoPoint.dhaka);
      expect(find.text('Greenline Auto Care'), findsOneWidget);
      expect(find.text('Pending verification'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const Key('garage-manage-services')), 300, scrollable: find.byType(Scrollable).first);
      await tap(tester, find.byKey(const Key('garage-manage-services')));
      await tap(tester, find.byKey(const Key('service-1')));
      await tap(tester, find.byKey(const Key('services-save')));
      expect(find.text('Enter a price (BDT).'), findsOneWidget); // price required

      await tester.enterText(find.byKey(const Key('service-1-price')), '2500');
      await tester.enterText(find.byKey(const Key('service-1-minutes')), '45');
      await tap(tester, find.byKey(const Key('services-save')));

      expect(garages.mine!.services.single.startingPrice, 2500);
      expect(find.text('Oil & filter change'), findsOneWidget);
      expect(find.text('৳2,500+'), findsOneWidget);
    });

    testWidgets('customer searches garages and opens details', (tester) async {
      final garages = FakeGarageApi(others: const [
        Garage(
          id: 1,
          name: 'Greenline Auto Care',
          businessPhone: '01812345678',
          address: 'House 21, Road 7',
          area: 'Dhanmondi',
          status: GarageStatus.verified,
          opensAt: '09:00',
          closesAt: '20:00',
          services: [
            OfferedService(serviceId: 1, name: 'Oil & filter change', startingPrice: 2500, estimatedMinutes: 45),
            OfferedService(serviceId: 2, name: 'Brake service', startingPrice: 1000),
          ],
        ),
        Garage(
          id: 2,
          name: 'Metro Motor Works',
          businessPhone: '01912345678',
          address: 'Ring Road',
          area: 'Mohammadpur',
          status: GarageStatus.pending,
          services: [OfferedService(serviceId: 3, name: 'Car wash', startingPrice: 500)],
        ),
      ]);
      await pumpSignedIn(tester, role: UserRole.customer, garages: garages);

      await tap(tester, find.text('Garages'));
      expect(find.text('2 garages found'), findsOneWidget);
      expect(find.text('৳1,000'), findsOneWidget); // "From" price = cheapest service

      // Filter by service chip.
      await tap(tester, find.widgetWithText(ChoiceChip, 'Oil & filter change'));
      expect(find.text('1 garage found'), findsOneWidget);
      expect(find.text('Metro Motor Works'), findsNothing);

      // Back to all (scroll the chip row back first), then search by area.
      await tester.drag(find.widgetWithText(ChoiceChip, 'Oil & filter change'), const Offset(400, 0));
      await tester.pumpAndSettle();
      await tap(tester, find.widgetWithText(ChoiceChip, 'All'));
      expect(find.text('2 garages found'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('garage-search')), 'dhanmondi');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('1 garage found'), findsOneWidget);

      await tap(tester, find.text('Greenline Auto Care'));
      expect(find.text('Garage details'), findsOneWidget);
      expect(find.text('Verified garage'), findsOneWidget);
      expect(find.text('Open 09:00 – 20:00'), findsOneWidget);
      expect(find.text('৳2,500+'), findsOneWidget);
      expect(find.text('About 45 min'), findsOneWidget);
    });
  });
}
