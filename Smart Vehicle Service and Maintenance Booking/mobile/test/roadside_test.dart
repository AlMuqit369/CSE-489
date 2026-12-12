import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/geo.dart';
import 'package:smart_vehicle_service/models/roadside.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 4000);
  await tester.pumpAndSettle();
}

Finder _status(String label) =>
    find.descendant(of: find.byKey(const Key('roadside-status')), matching: find.text(label));

Finder _nav(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  testWidgets('customer asks for help, follows the shop and pays online', (tester) async {
    final roadside = FakeRoadsideApi();
    final links = FakeLinks();
    const here = GeoPoint(23.7937, 90.4066);
    await pumpSignedIn(tester, role: UserRole.customer, roadside: roadside, links: links,
        location: FakeLocationService(here: here));
    await _tall(tester);

    await tap(tester, find.byKey(const Key('home-roadside')));
    expect(find.text('Roadside help'), findsOneWidget);
    // Nothing chosen yet.
    await tap(tester, find.byKey(const Key('help-send')));
    expect(find.text("Choose what's wrong."), findsOneWidget);
    await tap(tester, find.byKey(const Key('problem-battery')));
    await tap(tester, find.byKey(const Key('help-send')));
    expect(find.text('Share where the car is.'), findsOneWidget);

    await tap(tester, find.byKey(const Key('help-my-location')));
    expect(roadside.lastNear, here);
    expect(find.text('1 shop nearby can come'), findsOneWidget);
    expect(find.text('2.4 km · call-out ৳500'), findsOneWidget);
    expect(find.text('Your current location'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('help-note')), 'Opposite the metro gate');
    await tester.enterText(find.byKey(const Key('help-description')), 'Clicks but will not crank');
    // The phone comes from the account.
    expect(find.text('01712345678'), findsOneWidget);
    await tap(tester, find.byKey(const Key('help-send')));

    expect(roadside.lastInput?.problem, RoadsideProblem.battery);
    expect(roadside.lastInput?.location, here);
    expect(roadside.lastInput?.locationNote, 'Opposite the metro gate');
    expect(_status('Finding a shop'), findsOneWidget);
    expect(find.textContaining('Waiting for a shop nearby to accept. Keep your phone on.'), findsOneWidget);
    expect(find.byKey(const Key('pin-car')), findsOneWidget);
    expect(find.byKey(const Key('roadside-pay')), findsNothing);

    // Home shows the request in progress.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Roadside help: finding a shop'), findsOneWidget);

    // The shop accepts; the page shows who is coming and both pins.
    final id = roadside.stored.single['id'] as int;
    roadside.shopAccepts(id, eta: 25);
    await tap(tester, find.byKey(const Key('home-roadside')));
    expect(_status('Shop accepted'), findsOneWidget);
    expect(find.textContaining('Greenline Auto Care is coming. About 25 min'), findsOneWidget);
    expect(find.byKey(const Key('pin-shop')), findsOneWidget);
    expect(find.text('Call-out fee ৳500 (work extra)'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-call-shop')));
    expect(links.opened.last.toString(), 'tel:01811111111');

    // Done and billed: pay online (the first try is declined).
    roadside.shopSets(id, 'completed', amount: 1200);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('home-roadside')));
    expect(find.text('Not paid yet'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-pay')));
    await tap(tester, find.byKey(const Key('sandbox-fail')));
    expect(find.text('The payment was declined (sandbox). Nothing was charged; try again.'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-pay')));
    await tap(tester, find.byKey(const Key('sandbox-confirm')));
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Transaction SBX-TEST01'), findsOneWidget);

    // Home offers a new request again; the finished one is under history.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Car broke down? Get roadside help'), findsOneWidget);
    await tap(tester, find.byKey(const Key('home-roadside')));
    await tap(tester, find.byKey(const Key('roadside-history')));
    expect(find.text('Past requests'), findsOneWidget);
    expect(find.byKey(Key('roadside-$id')), findsOneWidget);
  });

  testWidgets('customer can cancel, and is told when no shop is near', (tester) async {
    final roadside = FakeRoadsideApi(helpers: []);
    await pumpSignedIn(tester, role: UserRole.customer, roadside: roadside);
    await _tall(tester);

    await tap(tester, find.byKey(const Key('home-roadside')));
    await tap(tester, find.byKey(const Key('problem-flat_tyre')));
    await tap(tester, find.byKey(const Key('help-my-location')));
    expect(find.byKey(const Key('help-nobody')), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('help-send'))).onPressed, isNull);

    roadside.helpers = [const RoadsideHelper(id: 1, name: 'Greenline Auto Care', fee: 500, distanceKm: 2.4)];
    await tap(tester, find.byKey(const Key('help-my-location')));
    await tap(tester, find.byKey(const Key('help-send')));
    expect(_status('Finding a shop'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-cancel')));
    await tap(tester, find.text('Cancel request').last);
    expect(_status('Cancelled'), findsOneWidget);
    expect(roadside.stored.single['status'], 'cancelled');
    expect(find.byKey(const Key('roadside-cancel')), findsNothing);
  });

  testWidgets('a request nobody accepts: call a shop directly, then ask again once it closes', (tester) async {
    final roadside = FakeRoadsideApi();
    final links = FakeLinks();
    await pumpSignedIn(tester, role: UserRole.customer, roadside: roadside, links: links);
    await _tall(tester);

    await tap(tester, find.byKey(const Key('home-roadside')));
    await tap(tester, find.byKey(const Key('problem-wont_start')));
    await tap(tester, find.byKey(const Key('help-my-location')));
    await tester.enterText(find.byKey(const Key('help-note')), 'Near the bus stop');
    await tap(tester, find.byKey(const Key('help-send')));
    // Says when it will close; no "call directly" yet.
    expect(find.textContaining('If no shop accepts by'), findsOneWidget);
    expect(find.byKey(const Key('roadside-call-directly')), findsNothing);
    final id = roadside.stored.single['id'] as int;

    // 12 minutes later nobody has answered: nearby shops to call.
    roadside.waited(id, 12);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('home-roadside')));
    expect(find.text('No shop has answered yet'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-call-helper-1')));
    expect(links.opened.last.toString(), 'tel:01811111111');

    // 30 minutes: closed by the server.
    roadside.expire(id);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('home-roadside')));
    expect(_status('No shop accepted'), findsOneWidget);
    expect(find.textContaining('No shop accepted in time, so the request was closed.'), findsOneWidget);
    expect(find.byKey(const Key('roadside-cancel')), findsNothing);

    // Ask again: the form is filled from the old request.
    await tap(tester, find.byKey(const Key('roadside-ask-again')));
    expect(find.text('Roadside help'), findsOneWidget);
    expect(find.text('Near the bus stop'), findsOneWidget);
    expect(find.text('1 shop nearby can come'), findsOneWidget);
    await tap(tester, find.byKey(const Key('help-send')));
    expect(roadside.stored.length, 2);
    expect(roadside.lastInput?.problem, RoadsideProblem.wontStart);
    expect(roadside.lastInput?.locationNote, 'Near the bus stop');
    expect(_status('Finding a shop'), findsOneWidget);
  });

  testWidgets('shop accepts a request nearby, goes out and finishes with cash', (tester) async {
    final roadside = FakeRoadsideApi(shopSide: true, requests: [
      FakeRoadsideApi.openRequest(7, note: 'Banani Road 11, near the mosque'),
      FakeRoadsideApi.openRequest(8, problem: 'fuel'),
    ]);
    final links = FakeLinks();
    await pumpSignedIn(tester, role: UserRole.garageOwner, roadside: roadside, links: links);
    await _tall(tester);

    expect(find.text('2 roadside requests near you'), findsOneWidget);
    await tap(tester, find.byKey(const Key('home-roadside-requests')));
    expect(find.text('Near you, waiting for a shop'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-8')));
    await tap(tester, find.byKey(const Key('roadside-decline')));
    expect(find.byKey(const Key('roadside-8')), findsNothing);

    await tap(tester, find.byKey(const Key('roadside-7')));
    // The phone stays hidden until the shop accepts.
    expect(find.text('Phone shown once you accept'), findsOneWidget);
    expect(find.text('Banani Road 11, near the mosque'), findsOneWidget);
    expect(find.text('Nearest branch: Greenline Auto Care, 5.8 km away'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('roadside-eta')), '2');
    await tap(tester, find.byKey(const Key('roadside-accept')));
    expect(find.text('Say how many minutes you need to get there (5 to 240).'), findsOneWidget);
    // Send the Uttara branch instead.
    await tap(tester, find.byKey(const Key('roadside-branch')));
    await tap(tester, find.text('Greenline - Uttara · 9.1 km · ৳400').last);
    expect(find.text('Accept · call-out ৳400'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('roadside-eta')), '30');
    await tap(tester, find.byKey(const Key('roadside-accept')));
    expect(_status('Shop accepted'), findsOneWidget);
    expect(find.text('01712345678'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-directions')));
    expect(links.opened.last.toString(), contains('23.7937'));

    await tap(tester, find.byKey(const Key('roadside-next'))); // on the way
    expect(_status('On the way'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-next'))); // arrived
    expect(find.byKey(const Key('roadside-release')), findsNothing);
    await tap(tester, find.byKey(const Key('roadside-next'))); // finish
    expect(find.text('Total charged (৳)'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('roadside-amount')), '1500');
    await tester.enterText(find.byKey(const Key('roadside-work')), 'Jump-started; battery needs replacing soon');
    await tap(tester, find.byKey(const Key('roadside-finish')));
    expect(_status('Done'), findsOneWidget);
    expect(find.text('Not paid yet'), findsOneWidget);
    await tap(tester, find.byKey(const Key('roadside-cash')));
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Payment: Cash'), findsOneWidget);
    expect(roadside.stored.single['final_amount'], 1500);
  });

  testWidgets('shop sets up roadside help and can drop a job', (tester) async {
    final roadside = FakeRoadsideApi(shopSide: true, requests: [FakeRoadsideApi.openRequest(7)]);
    await roadside.accept(7, etaMinutes: 20);
    final garages = FakeGarageApi(
      mine: const Garage(
        id: 1,
        name: 'Greenline Auto Care',
        businessPhone: '01811111111',
        address: 'House 21, Road 7, Dhanmondi',
        status: GarageStatus.verified,
      ),
    );
    await pumpSignedIn(tester, role: UserRole.garageOwner, roadside: roadside, garages: garages);
    await _tall(tester);

    expect(find.text('Roadside requests · 1 in progress'), findsOneWidget);
    await tap(tester, find.byKey(const Key('home-roadside-requests')));
    await tap(tester, find.byKey(const Key('roadside-7')));
    await tap(tester, find.byKey(const Key('roadside-release')));
    await tap(tester, find.text('Drop the job').last);
    expect(find.text('Enter a reason.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Our van broke down');
    await tap(tester, find.text('Drop the job').last);
    expect(find.text('The request is open for other shops again.'), findsOneWidget);
    expect(find.byKey(const Key('roadside-7')), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, _nav('My garage'));
    expect(find.text('Off: turn on to go out to breakdowns'), findsOneWidget);
    await tap(tester, find.byKey(const Key('garage-roadside')));
    await tap(tester, find.byKey(const Key('roadside-offered')));
    await tester.enterText(find.byKey(const Key('roadside-fee')), '450');
    await tester.enterText(find.byKey(const Key('roadside-radius')), '500');
    await tap(tester, find.byKey(const Key('roadside-save')));
    expect(find.text('Enter 1 to 100 km.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('roadside-radius')), '12');
    // The shop is not on the map yet: the server refuses.
    await tap(tester, find.byKey(const Key('roadside-save')));
    expect(find.text('Set your shop location on the map first (Edit profile).'), findsWidgets);

    garages.mine = Garage(
      id: 1,
      name: 'Greenline Auto Care',
      businessPhone: '01811111111',
      address: 'House 21, Road 7, Dhanmondi',
      status: GarageStatus.verified,
      location: GeoPoint.dhaka,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('garage-roadside')));
    await tap(tester, find.byKey(const Key('roadside-offered')));
    await tester.enterText(find.byKey(const Key('roadside-fee')), '450');
    await tester.enterText(find.byKey(const Key('roadside-radius')), '12');
    await tap(tester, find.byKey(const Key('roadside-save')));
    expect(garages.savedRoadside?.fee, 450);
    expect(garages.savedRoadside?.radiusKm, 12);
    expect(find.text('Up to 12 km · call-out ৳450'), findsOneWidget);
  });
}
