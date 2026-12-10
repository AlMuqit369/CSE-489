import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/mechanic.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;
import 'quotation_test.dart' show tapDown;

const _garage = Garage(
  id: 1,
  name: 'Greenline Auto Care',
  businessPhone: '01811111111',
  address: 'House 21, Road 7',
  status: GarageStatus.verified,
);

/// Signs in on a very tall screen so whole pages are built.
Future<void> _pump(WidgetTester tester, UserRole role, FakeBookingApi bookings, [FakeGarageApi? garages]) async {
  await pumpSignedIn(tester, role: role, bookings: bookings, garages: garages ?? FakeGarageApi(mine: _garage));
  tester.view.physicalSize = const Size(1080, 9000);
  await tester.pumpAndSettle();
}

Future<void> _openBooking(WidgetTester tester, {required String tab, required String tabLabel}) async {
  await tap(tester, find.text(tab));
  await tap(tester, find.textContaining(tabLabel).first);
  await tap(tester, find.text('Oil & filter change'));
}

const _rafiqAssigned = BookingMechanic(id: 7, fullName: 'Rafiq Hasan', status: AssignmentStatus.assigned);
const _rafiqAccepted = BookingMechanic(id: 7, fullName: 'Rafiq Hasan', status: AssignmentStatus.accepted);

void main() {
  group('Garage owner: mechanics', () {
    testWidgets('lists, adds and removes mechanics', (tester) async {
      final garages = FakeGarageApi(mine: _garage);
      await _pump(tester, UserRole.garageOwner, FakeBookingApi(role: 'garage_owner'), garages);
      await tap(tester, find.text('My garage'));
      await tap(tester, find.byKey(const Key('garage-mechanics')));

      expect(find.text('Rafiq Hasan'), findsOneWidget);
      expect(find.text('1 open job'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget); // Sumi

      // --- Add a mechanic ---
      await tap(tester, find.byKey(const Key('mechanic-add')));
      await tap(tester, find.byKey(const Key('mechanic-save')));
      expect(find.text('Enter your full name.'), findsOneWidget);
      expect(find.text('Password must be at least 8 characters.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('mechanic-full_name')), 'Karim Uddin');
      await tester.enterText(find.byKey(const Key('mechanic-phone')), '01611111111'); // Rafiq's
      await tester.enterText(find.byKey(const Key('mechanic-email')), 'karim@example.com');
      await tester.enterText(find.byKey(const Key('mechanic-password')), 'Mech1234');
      await tester.enterText(find.byKey(const Key('mechanic-specialty')), 'Electrics');
      await tap(tester, find.byKey(const Key('mechanic-save')));
      expect(find.text('An account with this phone number already exists.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('mechanic-phone')), '01633333333');
      await tap(tester, find.byKey(const Key('mechanic-save')));
      expect(find.text('Karim Uddin'), findsOneWidget);
      expect(find.text('Electrics · 01633333333'), findsOneWidget);
      expect(garages.staff.length, 3);

      // --- Rafiq still has an open job ---
      await tapDown(tester, find.byKey(const Key('mechanic-active-7')));
      await tap(tester, find.widgetWithText(FilledButton, 'Remove'));
      expect(find.text('Reassign their 1 open job first.'), findsOneWidget);
      expect(garages.staff.firstWhere((m) => m.id == 7).isActive, isTrue);

      // --- Sumi is free ---
      await tapDown(tester, find.byKey(const Key('mechanic-active-8')));
      expect(find.text('Remove Sumi Akter?'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Remove'));
      expect(find.text('Removed'), findsOneWidget);
      expect(garages.staff.firstWhere((m) => m.id == 8).isActive, isFalse);
    });

    testWidgets('assigns a job, then moves it to another mechanic', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [
          FakeBookingApi.sample(
            status: BookingStatus.confirmed,
            role: 'garage_owner',
            next: const [BookingStatus.inspection, BookingStatus.inProgress, BookingStatus.cancelled],
          ),
        ],
      );
      await _pump(tester, UserRole.garageOwner, bookings);
      await _openBooking(tester, tab: 'Bookings', tabLabel: 'Upcoming');

      expect(find.text('Assign a mechanic to this job'), findsOneWidget);
      expect(find.text('No mechanic yet'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('mechanic-assign')));
      expect(find.text('Assign a mechanic'), findsOneWidget);
      expect(find.text('Brakes & suspension · 1 open job'), findsOneWidget);

      // Nothing chosen yet.
      final confirm = find.byKey(const Key('assign-confirm'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tap(tester, find.byKey(const Key('pick-mechanic-7')));
      await tester.enterText(find.byKey(const Key('assign-note')), 'Check the rotors too');
      await tap(tester, confirm);

      expect(find.text('Job assigned to Rafiq Hasan'), findsOneWidget);
      expect(find.text('Waiting for them to accept'), findsOneWidget);
      expect(find.text('“Assigned to Rafiq Hasan: Check the rotors too”'), findsOneWidget);

      await tapDown(tester, find.byKey(const Key('mechanic-assign')));
      expect(find.text('Change mechanic'), findsWidgets);
      expect(find.textContaining('On this job'), findsOneWidget);
      await tap(tester, find.byKey(const Key('pick-mechanic-8')));
      await tap(tester, find.byKey(const Key('assign-confirm')));
      expect(find.text('“Job moved from Rafiq Hasan to Sumi Akter”'), findsOneWidget);
      expect(bookings.bookings.single.mechanic!.fullName, 'Sumi Akter');

      // The list card shows who is on the job.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Sumi Akter (not accepted yet)'), findsOneWidget);
    });

    testWidgets('hands a paid car back: ready for pickup, then delivered', (tester) async {
      final bookings = FakeBookingApi(
        role: 'garage_owner',
        bookings: [
          FakeBookingApi.sample(
            status: BookingStatus.completed,
            role: 'garage_owner',
            next: const [BookingStatus.readyForPickup, BookingStatus.delivered],
            mechanic: const BookingMechanic(id: 7, fullName: 'Rafiq Hasan', status: AssignmentStatus.completed),
            invoice: FakeBookingApi.invoiceFor(FakeBookingApi.brakeJob, paid: 5250),
          ),
        ],
      );
      await _pump(tester, UserRole.garageOwner, bookings);
      await _openBooking(tester, tab: 'Bookings', tabLabel: 'Upcoming');

      expect(find.text('Paid. Hand the vehicle back'), findsOneWidget);
      expect(find.text('Repair finished'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('booking-action-ready_for_pickup')));
      expect(find.text('READY FOR PICKUP'), findsOneWidget);
      await tapDown(tester, find.byKey(const Key('booking-action-delivered')));
      expect(find.text('DELIVERED'), findsOneWidget);
      expect(bookings.bookings.single.status, BookingStatus.delivered);
    });
  });

  group('Mechanic', () {
    testWidgets('accepts a new job and starts the inspection', (tester) async {
      final bookings = FakeBookingApi(
        role: 'mechanic',
        bookings: [FakeBookingApi.sample(status: BookingStatus.confirmed, role: 'mechanic', mechanic: _rafiqAssigned)],
      );
      await _pump(tester, UserRole.mechanic, bookings);

      expect(find.text('1 new job to accept'), findsOneWidget);
      expect(find.text('Jobs'), findsOneWidget);
      expect(find.text('Garages'), findsNothing);
      await _openBooking(tester, tab: 'Jobs', tabLabel: 'New');

      expect(find.text('Accept or decline this job'), findsOneWidget);
      expect(find.byKey(const Key('booking-action-inspection')), findsNothing); // accept first
      await tapDown(tester, find.byKey(const Key('job-accept')));
      expect(find.text('Job accepted'), findsOneWidget);
      expect(find.byKey(const Key('job-accept')), findsNothing);
      expect(find.text('Start the inspection when the vehicle arrives'), findsOneWidget);

      await tapDown(tester, find.byKey(const Key('booking-action-inspection')));
      expect(find.text('INSPECTION'), findsOneWidget);
      expect(find.byKey(const Key('inspection-edit')), findsOneWidget);
      expect(find.textContaining('The garage prices the repair from your report'), findsOneWidget);
    });

    testWidgets('declines a job with a reason', (tester) async {
      final bookings = FakeBookingApi(
        role: 'mechanic',
        bookings: [FakeBookingApi.sample(status: BookingStatus.confirmed, role: 'mechanic', mechanic: _rafiqAssigned)],
      );
      await _pump(tester, UserRole.mechanic, bookings);
      await _openBooking(tester, tab: 'Jobs', tabLabel: 'New');

      await tapDown(tester, find.byKey(const Key('job-decline')));
      await tap(tester, find.widgetWithText(FilledButton, 'Decline job'));
      expect(find.text('Tell the garage why.'), findsOneWidget); // reason required
      await tester.enterText(find.byType(TextField).last, 'On leave that day');
      await tap(tester, find.widgetWithText(FilledButton, 'Decline job'));

      expect(find.text('Job declined'), findsOneWidget);
      expect(find.text('No new jobs'), findsOneWidget); // back on the list
      expect(bookings.bookings, isEmpty);
    });

    testWidgets('posts progress and completes the repair', (tester) async {
      final bookings = FakeBookingApi(
        role: 'mechanic',
        bookings: [
          FakeBookingApi.sample(
            status: BookingStatus.inProgress,
            role: 'mechanic',
            next: const [BookingStatus.completed],
            mechanic: _rafiqAccepted,
          ),
        ],
      );
      await _pump(tester, UserRole.mechanic, bookings);
      expect(find.text('Working on'), findsOneWidget); // Home
      await _openBooking(tester, tab: 'Jobs', tabLabel: 'Working');

      // The mechanic sees whose car it is, but not their phone number.
      expect(find.text('Alex Morgan'), findsOneWidget);
      expect(find.text('Customer'), findsOneWidget);
      expect(find.text('No progress updates yet.'), findsOneWidget);

      await tapDown(tester, find.byKey(const Key('update-post')));
      await tap(tester, find.byKey(const Key('update-send')));
      expect(find.text('Describe the progress (at least 3 characters).'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('update-message')), 'Old pads removed');
      await tester.drag(find.byKey(const Key('update-progress')), const Offset(150, 0));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('update-send')));

      final percent = bookings.lastProgress!;
      expect(percent, greaterThan(0));
      expect(find.text('Update posted'), findsOneWidget);
      expect(find.text('Old pads removed'), findsOneWidget);
      expect(find.text('$percent%'), findsOneWidget);

      await tapDown(tester, find.byKey(const Key('booking-action-completed')));
      expect(find.text('COMPLETED'), findsOneWidget);
      expect(find.byKey(const Key('update-post')), findsNothing);
      expect(find.text('100%'), findsOneWidget);
      expect(bookings.bookings.single.mechanic!.status, AssignmentStatus.completed);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Done'));
      expect(find.text('Oil & filter change'), findsOneWidget);
    });
  });

  testWidgets('customer follows the repair and sees the mechanic by name', (tester) async {
    final bookings = FakeBookingApi(
      bookings: [
        FakeBookingApi.sample(
          status: BookingStatus.inProgress,
          mechanic: _rafiqAccepted,
          progressPercent: 60,
          repairUpdates: [
            RepairUpdate(
              message: 'New pads fitted, test drive next',
              progressPercent: 60,
              updatedBy: 'Rafiq Hasan',
              createdAt: DateTime(2026, 12, 3, 14),
            ),
            RepairUpdate(message: 'Old pads removed', progressPercent: 30, createdAt: DateTime(2026, 12, 3, 12)),
          ],
        ),
      ],
    );
    await _pump(tester, UserRole.customer, bookings);
    expect(find.text('60% done'), findsOneWidget); // next appointment card on Home
    await _openBooking(tester, tab: 'Bookings', tabLabel: 'Upcoming');

    expect(find.text('Your mechanic'), findsOneWidget);
    expect(find.text('Rafiq Hasan'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    expect(find.text('New pads fitted, test drive next'), findsOneWidget);
    expect(find.text('Old pads removed'), findsOneWidget);
    expect(find.byKey(const Key('update-post')), findsNothing);
    expect(find.byKey(const Key('mechanic-assign')), findsNothing);
  });
}
