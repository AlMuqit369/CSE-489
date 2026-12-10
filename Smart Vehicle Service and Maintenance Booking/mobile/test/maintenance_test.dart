import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/maintenance.dart';
import 'package:smart_vehicle_service/models/vehicle.dart';
import 'package:smart_vehicle_service/screens/vehicles/maintenance_widgets.dart' show shortDate;

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

DateTime get _today {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

DateTime _daysAgo(int n) => _today.subtract(Duration(days: n));

/// A customer with one car at 42,650 km (vehicle id 1).
Future<FakeVehicleApi> _withCar() async {
  final api = FakeVehicleApi();
  await api.create(const VehicleInput(
    registrationNumber: 'GA-1234',
    make: 'Toyota',
    model: 'Corolla',
    type: VehicleType.sedan,
    modelYear: 2019,
    mileageKm: 42650,
  ));
  return api;
}

/// Signs in on a very tall screen so whole pages are built.
Future<void> _pump(WidgetTester tester, FakeVehicleApi api, {FakeBookingApi? bookings}) async {
  await pumpSignedIn(tester, role: UserRole.customer, vehicles: api, bookings: bookings);
  tester.view.physicalSize = const Size(1080, 9000);
  await tester.pumpAndSettle();
}

Future<void> _openCar(WidgetTester tester) async {
  await tap(tester, find.text('Vehicles'));
  await tap(tester, find.byKey(const Key('vehicle-card-1')));
}

Finder _in(Key key, Finder f) => find.descendant(of: find.byKey(key), matching: f);

String _field(WidgetTester tester, String key) => tester
    .widget<EditableText>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText)))
    .controller
    .text;

String _mileage(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('vehicle-mileage-text'))).data!;

void main() {
  testWidgets('adds reminders, sees the most urgent first, and marks one done', (tester) async {
    final api = await _withCar();
    await api.addReminder(1, ReminderInput(title: 'Brake inspection', dueDate: _today.add(const Duration(days: 5))));
    api.storedReminders.single.dueDate = _daysAgo(3); // now overdue
    await _pump(tester, api);

    // Home and the vehicle list point at it.
    expect(_in(const Key('home-next-reminder'), find.text('Brake inspection · 3 days overdue')), findsOneWidget);
    await tap(tester, find.text('Vehicles'));
    expect(_in(const Key('vehicle-due-1'), find.text('1 due')), findsOneWidget);
    expect(find.text('Next: Brake inspection · 3 days overdue'), findsOneWidget);

    await tap(tester, find.byKey(const Key('vehicle-card-1')));
    expect(find.text('Toyota Corolla'), findsOneWidget); // app bar
    expect(_mileage(tester), '42,650 km');
    expect(_in(const Key('reminder-1'), find.text('3 days overdue')), findsOneWidget);
    expect(find.textContaining('No services yet'), findsOneWidget);

    // A new reminder: checks first, then by mileage with a repeat.
    await tap(tester, find.byKey(const Key('reminder-add')));
    expect(find.text('New reminder'), findsOneWidget);
    await tap(tester, find.byKey(const Key('reminder-save')));
    expect(find.text('Say what is due, e.g. Oil change.'), findsOneWidget);
    expect(find.text('Set a date, a mileage, or both.'), findsOneWidget);

    await tap(tester, find.byKey(const Key('suggest-Oil change')));
    expect(_field(tester, 'reminder-title'), 'Oil change');
    await tester.enterText(find.byKey(const Key('reminder-due-km')), '42000');
    await tap(tester, find.byKey(const Key('reminder-save')));
    expect(find.text('Enter more than 42,650 km.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('reminder-due-km')), '42950');
    await tester.enterText(find.byKey(const Key('reminder-repeat-km')), '5000');
    await tester.enterText(find.byKey(const Key('reminder-notes')), 'Synthetic 5W-30');
    await tap(tester, find.byKey(const Key('reminder-save')));

    expect(find.text('Reminder added'), findsOneWidget);
    expect(_in(const Key('reminder-2'), find.text('Due at 42,950 km (300 km to go)')), findsOneWidget);
    expect(_in(const Key('reminder-2'), find.text('Every 5,000 km · Synthetic 5W-30')), findsOneWidget);

    // A yearly renewal, by date.
    await tap(tester, find.byKey(const Key('reminder-add')));
    await tap(tester, find.byKey(const Key('suggest-Registration renewal')));
    await tap(tester, find.byKey(const Key('reminder-in-12')));
    await tester.enterText(find.byKey(const Key('reminder-repeat-months')), '12');
    await tap(tester, find.byKey(const Key('reminder-save')));
    final stored = api.storedReminders.last;
    expect(stored.dueDate, DateTime(_today.year + 1, _today.month, _today.day));
    expect(_in(const Key('reminder-3'), find.text('Due ${shortDate(stored.dueDate!)}')), findsOneWidget);

    // Overdue, then soon, then planned.
    double y(int id) => tester.getTopLeft(find.byKey(Key('reminder-$id'))).dy;
    expect(y(1) < y(2) && y(2) < y(3), isTrue);

    // Done at 43,000 km: logged, and the next one is set from that reading.
    await tap(tester, find.byKey(const Key('reminder-done-2')));
    expect(find.text('Oil change done?'), findsOneWidget);
    expect(find.text('The next one is set every 5,000 km from now.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('done-odometer')), '42000');
    await tap(tester, find.byKey(const Key('done-confirm')));
    expect(find.text('The vehicle is already at 42,650 km.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('done-odometer')), '43000');
    await tap(tester, find.byKey(const Key('done-confirm')));

    expect(find.text('Oil change done. Next: Due at 48,000 km (5,000 km to go)'), findsOneWidget);
    expect(_mileage(tester), '43,000 km');
    expect(find.byKey(const Key('reminder-2')), findsNothing);
    expect(_in(const Key('reminder-4'), find.text('Due at 48,000 km (5,000 km to go)')), findsOneWidget);
    expect(api.records.single.title, 'Oil change');
    expect(_in(const Key('record-1'), find.text('43,000 km')), findsOneWidget);
    expect(_in(const Key('record-1'), find.text('Logged by you')), findsOneWidget);

    await tap(tester, find.text('Done recently (1)'));
    expect(_in(const Key('reminder-2'), find.text('Done ${shortDate(_today)} at 43,000 km')), findsOneWidget);
    expect(find.byKey(const Key('reminder-done-2')), findsNothing);

    // Delete the brake reminder.
    await tap(tester, find.byKey(const Key('reminder-menu-1')));
    await tap(tester, find.text('Delete'));
    expect(find.text('Brake inspection will be removed.'), findsOneWidget);
    await tap(tester, find.byKey(const Key('confirm-delete')));
    expect(find.text('Reminder deleted'), findsOneWidget);
    expect(find.byKey(const Key('reminder-1')), findsNothing);

    // Nothing is due now, so the list shows no badge.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('vehicle-due-1')), findsNothing);
    expect(find.textContaining('Next: Registration renewal'), findsOneWidget);
  });

  testWidgets('edits a reminder', (tester) async {
    final api = await _withCar();
    await api.addReminder(1, ReminderInput(title: 'Battery check', dueDate: _today.add(const Duration(days: 60))));
    await _pump(tester, api);
    await _openCar(tester);

    await tap(tester, find.byKey(const Key('reminder-1')));
    expect(find.text('Edit reminder'), findsOneWidget);
    expect(_field(tester, 'reminder-title'), 'Battery check');
    await tap(tester, find.byKey(const Key('reminder-in-1')));
    await tester.enterText(find.byKey(const Key('reminder-title')), 'Battery and terminals');
    await tap(tester, find.byKey(const Key('reminder-save')));

    expect(find.text('Reminder saved'), findsOneWidget);
    expect(_in(const Key('reminder-1'), find.text('Battery and terminals')), findsOneWidget);
    final due = api.storedReminders.single.dueDate!;
    expect(due.isAfter(_today), isTrue);
    expect(due.difference(_today).inDays, lessThanOrEqualTo(31));
  });

  testWidgets('updates the mileage; a lower reading is refused', (tester) async {
    final api = await _withCar();
    await api.addReminder(1, const ReminderInput(title: 'Tyre rotation', dueKm: 43000));
    await _pump(tester, api);
    await _openCar(tester);
    expect(_in(const Key('reminder-1'), find.text('Due at 43,000 km (350 km to go)')), findsOneWidget);

    await tap(tester, find.byKey(const Key('vehicle-update-mileage')));
    await tester.enterText(find.byKey(const Key('mileage-field')), '40000');
    await tap(tester, find.byKey(const Key('mileage-save')));
    expect(find.text('It was 42,650 km. Edit the vehicle to fix a mistake.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('mileage-field')), '43100');
    await tap(tester, find.byKey(const Key('mileage-save')));

    expect(find.text('Mileage updated'), findsOneWidget);
    expect(_mileage(tester), '43,100 km');
    expect(_in(const Key('reminder-1'), find.text('Due at 43,000 km (100 km past)')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_in(const Key('vehicle-due-1'), find.text('1 due')), findsOneWidget);
    expect(find.text('43,100 km'), findsOneWidget);
  });

  testWidgets('logs, edits and deletes services; booked ones are read-only', (tester) async {
    final api = await _withCar();
    api.addBookingRecord(
      1,
      ServiceRecord(
        id: 0,
        title: 'Brake service',
        serviceDate: _daysAgo(20),
        notes: 'Front brake pads, Service charge',
        odometerKm: 42600,
        cost: 5250,
        garageName: 'Greenline Auto Care',
        warrantyUntil: _today.add(const Duration(days: 160)),
        bookingCode: 'SVS-1001',
      ),
    );
    await api.addRecord(1, ServiceRecordInput(title: 'Wheel alignment', serviceDate: _daysAgo(200), cost: 1500));
    await api.addRecord(1, ServiceRecordInput(title: 'Oil change', serviceDate: _daysAgo(300), cost: 3000));
    await _pump(tester, api);
    await _openCar(tester);

    // Three newest, then "View all".
    expect(_in(const Key('record-1'), find.text('Greenline Auto Care')), findsOneWidget);
    expect(_in(const Key('record-1'), find.text('৳5,250')), findsOneWidget);
    expect(_in(const Key('record-1'), find.text('Booked · SVS-1001')), findsOneWidget);
    expect(
      _in(const Key('record-warranty-1'), find.text('Warranty to ${shortDate(_today.add(const Duration(days: 160)))}')),
      findsOneWidget,
    );
    expect(find.text('Last service ${shortDate(_daysAgo(20))}'), findsOneWidget);
    expect(find.byKey(const Key('history-view-all')), findsNothing);

    // A booked service cannot be edited.
    await tap(tester, find.byKey(const Key('record-1')));
    expect(find.text('Edit service'), findsNothing);

    // Log one.
    await tap(tester, find.byKey(const Key('history-add')));
    expect(find.text('Log a service'), findsOneWidget);
    await tap(tester, find.byKey(const Key('record-save')));
    expect(find.text('Say what was done, e.g. Oil change.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('record-title')), 'Battery replaced');
    await tester.enterText(find.byKey(const Key('record-odometer')), '50000');
    await tester.enterText(find.byKey(const Key('record-cost')), '6500');
    await tester.enterText(find.byKey(const Key('record-garage')), 'Local battery shop');
    await tap(tester, find.byKey(const Key('record-save')));

    expect(find.text('Service added to the history'), findsOneWidget);
    expect(_mileage(tester), '50,000 km'); // raised by the entry
    expect(find.text('Last service ${shortDate(_today)}'), findsOneWidget);
    expect(_in(const Key('record-4'), find.text('Logged by you')), findsOneWidget);
    expect(find.byKey(const Key('record-3')), findsNothing); // the oldest is past the first three

    // Edit it.
    await tap(tester, find.byKey(const Key('record-4')));
    expect(find.text('Edit service'), findsOneWidget);
    expect(_field(tester, 'record-cost'), '6500');
    await tester.enterText(find.byKey(const Key('record-cost')), '7000');
    await tap(tester, find.byKey(const Key('record-save')));
    expect(find.text('History updated'), findsOneWidget);
    expect(_in(const Key('record-4'), find.text('৳7,000')), findsOneWidget);

    // The full history adds up, and an entry can be deleted there.
    await tap(tester, find.byKey(const Key('history-view-all')));
    expect(find.text('Toyota Corolla history'), findsOneWidget);
    expect(find.text('4 services · ৳16,750 spent · 1 under warranty'), findsOneWidget);
    await tap(tester, find.byKey(const Key('record-2')));
    await tap(tester, find.byKey(const Key('record-delete')));
    expect(find.textContaining('Wheel alignment on'), findsOneWidget);
    await tap(tester, find.byKey(const Key('confirm-delete')));
    expect(find.text('3 services · ৳15,250 spent · 1 under warranty'), findsOneWidget);
    expect(api.records.map((r) => r.title), isNot(contains('Wheel alignment')));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history-view-all')), findsNothing);
    expect(find.byKey(const Key('record-3')), findsOneWidget);
  });

  testWidgets('a delivered booking offers a reminder for the next service', (tester) async {
    final api = await _withCar();
    final bookings = FakeBookingApi(bookings: [FakeBookingApi.sample(status: BookingStatus.delivered)]);
    await _pump(tester, api, bookings: bookings);
    await tap(tester, find.text('Bookings'));
    await tap(tester, find.text('History'));
    await tap(tester, find.text('Oil & filter change'));

    expect(find.text('Saved to your service history'), findsOneWidget);
    await tap(tester, find.byKey(const Key('next-service-reminder')));
    expect(find.text('New reminder'), findsOneWidget);
    expect(_field(tester, 'reminder-title'), 'Oil & filter change');
    await tap(tester, find.byKey(const Key('reminder-save')));

    expect(find.text('Reminder added'), findsOneWidget);
    final r = api.storedReminders.single;
    expect(r.title, 'Oil & filter change');
    expect(r.dueDate!.difference(_today).inDays, inInclusiveRange(178, 186));

    await tap(tester, find.byKey(const Key('next-service-history')));
    expect(_in(const Key('reminder-1'), find.text('Oil & filter change')), findsOneWidget);
  });
}
