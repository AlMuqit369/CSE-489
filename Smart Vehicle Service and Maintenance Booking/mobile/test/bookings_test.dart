import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/vehicle.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

const greenline = Garage(
  id: 1,
  name: 'Greenline Auto Care',
  businessPhone: '01812345678',
  address: 'House 21, Road 7',
  area: 'Dhanmondi',
  status: GarageStatus.verified,
  services: [
    OfferedService(serviceId: 1, name: 'Oil & filter change', startingPrice: 2500, estimatedMinutes: 45),
    OfferedService(serviceId: 2, name: 'Brake service', startingPrice: 1000),
  ],
);

Future<FakeVehicleApi> vehiclesWithCorolla() async {
  final api = FakeVehicleApi();
  await api.create(const VehicleInput(
    registrationNumber: 'GA-1234',
    make: 'Toyota',
    model: 'Corolla',
    type: VehicleType.sedan,
  ));
  return api;
}

Future<void> openBookingForm(WidgetTester tester) async {
  await tap(tester, find.text('Garages'));
  await tap(tester, find.text('Greenline Auto Care'));
  await tap(tester, find.byKey(const Key('garage-book')));
  expect(find.text('Book a service'), findsWidgets);
}

void main() {
  group('Customer booking', () {
    testWidgets('books a service and sees it in Bookings and on Home', (tester) async {
      final vehicles = await vehiclesWithCorolla();
      final bookings = FakeBookingApi(garages: const [greenline], vehicles: vehicles);
      await pumpSignedIn(
        tester,
        role: UserRole.customer,
        vehicles: vehicles,
        garages: FakeGarageApi(others: const [greenline]),
        bookings: bookings,
      );

      await openBookingForm(tester);

      // Nothing chosen yet -> asks for a service first.
      await tap(tester, find.byKey(const Key('book-submit')));
      expect(find.text('Choose a service.'), findsOneWidget);

      await tap(tester, find.byKey(const Key('book-service-1')));
      // Only one vehicle -> chosen automatically. Full slot can't be picked.
      expect(find.text('9:30 AM · Full'), findsOneWidget);
      await tap(tester, find.byKey(const Key('book-submit')));
      expect(find.text('Choose a time.'), findsOneWidget);

      await tap(tester, find.byKey(const Key('book-day-1'))); // tomorrow
      await tap(tester, find.byKey(const Key('book-slot-10:00')));
      expect(find.byKey(const Key('book-summary')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('book-issue')), 'Oil light is on');
      await tap(tester, find.byKey(const Key('book-submit')));

      // Details screen of the new booking.
      expect(bookings.bookings, hasLength(1));
      final made = bookings.bookings.single;
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(made.start, DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 10));
      expect(made.issueDescription, 'Oil light is on');
      expect(find.textContaining('Booking request sent'), findsOneWidget);
      expect(find.text('PENDING'), findsOneWidget);
      expect(find.byKey(const Key('booking-action-cancelled')), findsOneWidget);

      // Back to the garage, back to the list, then the Bookings tab.
      await tap(tester, find.byTooltip('Back'));
      await tap(tester, find.byTooltip('Back'));
      await tap(tester, find.text('Bookings'));
      expect(find.text('Upcoming (1)'), findsOneWidget);
      expect(find.text('Oil & filter change'), findsOneWidget);

      await tap(tester, find.text('Home'));
      expect(find.byKey(const Key('home-next-booking')), findsOneWidget);
    });

    testWidgets('customer cancels a pending booking with a reason', (tester) async {
      final bookings = FakeBookingApi(bookings: [
        FakeBookingApi.sample(next: const [BookingStatus.cancelled]),
      ]);
      await pumpSignedIn(tester, role: UserRole.customer, bookings: bookings);

      await tap(tester, find.text('Bookings'));
      await tap(tester, find.text('Oil & filter change'));
      await tap(tester, find.byKey(const Key('booking-action-cancelled')));
      await tester.enterText(find.byKey(const Key('status-reason')), 'Car sold');
      await tap(tester, find.widgetWithText(FilledButton, 'Cancel booking'));

      expect(bookings.bookings.single.status, BookingStatus.cancelled);
      expect(find.text('CANCELLED'), findsOneWidget);
      expect(find.text('“Car sold”'), findsOneWidget);
      expect(find.byKey(const Key('booking-action-cancelled')), findsNothing);

      await tap(tester, find.byTooltip('Back'));
      expect(find.text('No upcoming bookings'), findsOneWidget);
      await tap(tester, find.text('History'));
      expect(find.text('Cancelled'), findsOneWidget);
    });
  });

  group('Garage owner bookings', () {
    testWidgets('accepts, starts and completes a booking', (tester) async {
      final bookings = FakeBookingApi(role: 'garage_owner', bookings: [
        FakeBookingApi.sample(next: const [BookingStatus.confirmed, BookingStatus.rejected]),
      ]);
      await pumpSignedIn(tester, role: UserRole.garageOwner, bookings: bookings);
      tester.view.physicalSize = const Size(1080, 9000); // the finished booking is a long page
      await tester.pumpAndSettle();

      expect(find.text('1 new booking request'), findsOneWidget);
      await tap(tester, find.text('Bookings'));
      expect(find.text('Requests (1)'), findsOneWidget);

      await tap(tester, find.text('Oil & filter change'));
      expect(find.text('Alex Morgan'), findsOneWidget); // owner sees the customer
      await tap(tester, find.byKey(const Key('booking-action-confirmed')));
      expect(find.text('CONFIRMED'), findsOneWidget);

      await tap(tester, find.byKey(const Key('booking-action-in_progress')));
      expect(find.text('IN PROGRESS'), findsOneWidget);

      await tap(tester, find.byKey(const Key('booking-action-completed')));
      expect(find.text('COMPLETED'), findsOneWidget);
      expect(bookings.bookings.single.status, BookingStatus.completed);
      expect(find.byKey(const Key('booking-action-completed')), findsNothing);
    });

    testWidgets('rejects a request', (tester) async {
      final bookings = FakeBookingApi(role: 'garage_owner', bookings: [
        FakeBookingApi.sample(next: const [BookingStatus.confirmed, BookingStatus.rejected]),
      ]);
      await pumpSignedIn(tester, role: UserRole.garageOwner, bookings: bookings);

      await tap(tester, find.text('Bookings'));
      await tap(tester, find.text('Oil & filter change'));
      await tap(tester, find.byKey(const Key('booking-action-rejected')));
      await tester.enterText(find.byKey(const Key('status-reason')), 'Fully booked that day');
      await tap(tester, find.widgetWithText(FilledButton, 'Reject'));

      expect(bookings.bookings.single.status, BookingStatus.rejected);
      expect(find.text('REJECTED'), findsOneWidget);
    });
  });
}
