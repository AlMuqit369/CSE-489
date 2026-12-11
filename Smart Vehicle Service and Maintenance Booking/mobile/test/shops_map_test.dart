import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/geo.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

const _dhanmondi = GeoPoint(23.7465, 90.376);
const _gulshan = GeoPoint(23.7925, 90.4078);
const _uttara = GeoPoint(23.8728, 90.3984);

Garage _garage(int id, String name, String area, GeoPoint? at, {double rating = 0, String? whatsapp}) => Garage(
  id: id,
  name: name,
  businessPhone: '0181111111$id',
  whatsappNumber: whatsapp,
  address: 'Road $id, $area',
  area: area,
  status: GarageStatus.verified,
  averageRating: rating,
  location: at,
  services: const [OfferedService(serviceId: 3, name: 'Car wash', startingPrice: 600)],
);

FakeGarageApi _city() => FakeGarageApi(others: [
  _garage(1, 'Uttara Wash', 'Uttara', _uttara, rating: 4.8),
  _garage(2, 'Greenline Auto Care', 'Dhanmondi', _dhanmondi, rating: 4.1, whatsapp: '01811111112'),
  _garage(3, 'Gulshan Motors', 'Gulshan', _gulshan),
  _garage(4, 'No Pin Garage', 'Mirpur', null),
]);

List<String> _names(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text)))
    if (const ['Uttara Wash', 'Greenline Auto Care', 'Gulshan Motors', 'No Pin Garage'].contains(t.data)) t.data!,
];

Future<void> _pump(WidgetTester tester, {required UserRole role, FakeGarageApi? garages, FakeLocationService? location, FakeLinks? links}) async {
  await pumpSignedIn(tester, role: role, garages: garages, location: location, links: links);
  tester.view.physicalSize = const Size(1080, 4000);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Near me sorts garages by distance, filters by km and opens directions', (tester) async {
    final location = FakeLocationService(here: const GeoPoint(23.7461, 90.3742)); // in Dhanmondi
    final links = FakeLinks();
    await _pump(tester, role: UserRole.customer, garages: _city(), location: location, links: links);
    await tap(tester, find.text('Garages'));

    expect(_names(tester), ['Uttara Wash', 'Greenline Auto Care', 'Gulshan Motors', 'No Pin Garage']);
    expect(find.textContaining('away'), findsNothing);

    await tap(tester, find.byKey(const Key('near-me')));
    expect(location.calls, 1);
    expect(find.text('4 garages found, nearest first'), findsOneWidget);
    expect(_names(tester), ['Greenline Auto Care', 'Gulshan Motors', 'Uttara Wash', 'No Pin Garage']);
    expect(tester.widget<Text>(find.byKey(const Key('garage-distance-2'))).data, '190 m away');
    expect(tester.widget<Text>(find.byKey(const Key('garage-distance-3'))).data, '6.2 km away');
    expect(find.byKey(const Key('garage-distance-4')), findsNothing); // not on the map

    await tap(tester, find.byKey(const Key('within-5')));
    expect(_names(tester), ['Greenline Auto Care']);
    await tap(tester, find.byKey(const Key('within-any')));
    expect(_names(tester), hasLength(4));

    // Details: distance, call, WhatsApp with a greeting, directions to the pin.
    await tap(tester, find.text('Greenline Auto Care'));
    expect(tester.widget<Text>(find.byKey(const Key('garage-details-distance'))).data, '·  190 m away');
    expect(find.byKey(const Key('garage-details-map')), findsOneWidget);
    await tap(tester, find.byKey(const Key('garage-directions')));
    expect(links.opened.last.toString(),
        'https://www.google.com/maps/dir/?api=1&destination=23.7465%2C90.376');
    await tap(tester, find.byKey(const Key('garage-whatsapp')));
    expect(links.opened.last.host, 'wa.me');
    expect(links.opened.last.path, '/8801811111112');
    expect(links.opened.last.queryParameters['text'], contains('Greenline Auto Care'));
    await tap(tester, find.byKey(const Key('garage-call')));
    expect(links.opened.last.toString(), 'tel:01811111112');

    links.works = false;
    await tap(tester, find.byKey(const Key('garage-call')));
    expect(find.text('Could not open the phone app on this device.'), findsOneWidget);
  });

  testWidgets('without GPS the customer picks a place on the map', (tester) async {
    final location = FakeLocationService(error: 'Location permission was not given.');
    await _pump(tester, role: UserRole.customer, garages: _city(), location: location);
    await tap(tester, find.text('Garages'));

    await tap(tester, find.byKey(const Key('near-me')));
    expect(find.text('Location not available'), findsOneWidget);
    expect(find.text('Location permission was not given.'), findsOneWidget);
    await tap(tester, find.byKey(const Key('near-pick-on-map')));
    expect(find.text('Your location'), findsOneWidget);
    await tap(tester, find.byKey(const Key('picker-confirm'))); // the map starts at central Dhaka

    expect(find.text('Near picked place'), findsOneWidget);
    expect(_names(tester).first, 'Gulshan Motors');

    // The "my location" button in the picker shows the same error.
    await tap(tester, find.byKey(const Key('near-chip')));
    await tap(tester, find.byKey(const Key('picker-my-location')));
    expect(find.text('Location permission was not given.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Removing the place goes back to the normal order.
    await tap(tester, find.byTooltip('Stop sorting by distance'));
    expect(find.byKey(const Key('near-me')), findsOneWidget);
    expect(_names(tester).first, 'Uttara Wash');
  });

  testWidgets('map view shows a pin per garage and opens the one tapped', (tester) async {
    await _pump(tester, role: UserRole.customer, garages: _city());
    await tap(tester, find.text('Garages'));
    await tap(tester, find.byTooltip('Map'));

    expect(find.byKey(const Key('garage-map')), findsOneWidget);
    for (final id in [1, 2, 3]) {
      expect(find.byKey(Key('garage-pin-$id')), findsOneWidget);
    }
    expect(find.byKey(const Key('garage-pin-4')), findsNothing);
    expect(find.text('1 of 4 not on the map yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('garage-pin-3')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('garage-map-card')), matching: find.text('Gulshan Motors')),
        findsOneWidget);
    await tap(tester, find.byKey(const Key('garage-map-card')));
    expect(find.text('Garage details'), findsOneWidget);
    expect(find.text('Gulshan Motors'), findsWidgets);
  });

  testWidgets('owner opens a branch at a new location and switches between branches', (tester) async {
    final garages = FakeGarageApi(mine: _garage(2, 'Greenline Auto Care', 'Dhanmondi', _dhanmondi));
    await _pump(tester, role: UserRole.garageOwner, garages: garages,
        location: FakeLocationService(here: _uttara));
    await tap(tester, find.text('My garage'));

    expect(find.text('On the map at 23.74650, 90.37600'), findsOneWidget);
    expect(find.byKey(const Key('garage-branch-switch')), findsNothing); // only one garage

    await tap(tester, find.byKey(const Key('garage-open-branch')));
    expect(find.text('Open a new branch'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Greenline Auto Care - '), findsOneWidget);
    await tester.enterText(find.byKey(const Key('garage-name')), 'Greenline Auto Care - Uttara');
    await tester.enterText(find.byKey(const Key('garage-address')), 'House 9, Sector 7, Uttara');
    await tester.scrollUntilVisible(find.byKey(const Key('garage-save')), 300, scrollable: find.byType(Scrollable).first);
    await tap(tester, find.byKey(const Key('garage-save')));
    expect(find.text('Pin the garage on the map.'), findsOneWidget);

    await tap(tester, find.byKey(const Key('garage-set-location')));
    await tap(tester, find.byKey(const Key('picker-my-location')));
    await tap(tester, find.byKey(const Key('picker-confirm')));
    await tester.scrollUntilVisible(find.byKey(const Key('garage-save')), 300, scrollable: find.byType(Scrollable).first);
    await tap(tester, find.text('Send branch for approval'));

    final branch = garages.branchList.last;
    expect((branch.name, branch.status, branch.location), ('Greenline Auto Care - Uttara', GarageStatus.pending, _uttara));
    expect(garages.activeBranch, branch.id); // now working on the new branch
    expect(find.text('Greenline Auto Care - Uttara sent for approval. Add its services meanwhile.'), findsOneWidget);
    expect(find.text('Branch 2 of 2'), findsOneWidget);
    expect(find.textContaining("Customers can't find or book your garage"), findsOneWidget);

    // Switch back to the first garage.
    await tap(tester, find.byKey(const Key('garage-branch-switch')));
    await tap(tester, find.byKey(const Key('branch-2')));
    expect(garages.activeBranch, 2);
    expect(find.text('Now working on Greenline Auto Care'), findsOneWidget);
    expect(find.text('Branch 1 of 2'), findsOneWidget);
    expect(find.text('Greenline Auto Care'), findsOneWidget);
  });
}
