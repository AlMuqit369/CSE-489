import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/inventory.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

/// Pads (ok), engine oil (low) and wiper blades (out).
FakeInventoryApi _stock() => FakeInventoryApi(parts: [
  FakeInventoryApi.makePart(1, 'Front brake pads', unit: 'set', onHand: 6, minimum: 4, sku: 'BP-FRONT', unitCost: 3200, sellingPrice: 4200, supplierName: 'Rangs Auto Parts'),
  FakeInventoryApi.makePart(2, 'Engine oil 5W-30', unit: 'litre', onHand: 18, minimum: 20, sku: 'EO-5W30', unitCost: 900),
  FakeInventoryApi.makePart(3, 'Wiper blade 22"', onHand: 0, minimum: 2, sku: 'WB-22'),
]);

Future<void> _pump(WidgetTester tester, FakeInventoryApi inventory, {FakeBookingApi? bookings, UserRole role = UserRole.garageOwner}) async {
  await pumpSignedIn(tester, role: role, inventory: inventory, bookings: bookings);
  tester.view.physicalSize = const Size(1080, 9000);
  await tester.pumpAndSettle();
}

Finder _in(Key key, Finder f) => find.descendant(of: find.byKey(key), matching: f);

String _text(WidgetTester tester, Key key) => tester.widget<Text>(find.byKey(key)).data!;

String _stat(WidgetTester tester, String key) =>
    tester.widget<Text>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)).first).data!;

void main() {
  testWidgets('low-stock alert on Home opens the parts that need restocking', (tester) async {
    await _pump(tester, _stock());

    expect(_in(const Key('home-low-stock'), find.text('2 parts need restocking')), findsOneWidget);
    await tap(tester, find.byKey(const Key('home-low-stock')));

    expect(find.text('Inventory'), findsWidgets);
    expect(_stat(tester, 'inv-stat-parts'), '3');
    expect(_stat(tester, 'inv-stat-low'), '1');
    expect(_stat(tester, 'inv-stat-out'), '1');
    expect(_text(tester, const Key('inv-stock-value')), 'Stock value ৳35,400 at cost'); // 6 × 3,200 + 18 × 900
    expect(find.text('Needs restock (2)'), findsOneWidget);
    expect(find.byKey(const Key('part-1')), findsNothing);
    expect(_in(const Key('part-2'), find.text('Low stock')), findsOneWidget);
    expect(_in(const Key('part-3'), find.text('Out of stock')), findsOneWidget);

    await tap(tester, find.byKey(const Key('inv-filter-all')));
    expect(find.byKey(const Key('part-1')), findsOneWidget);
    expect(_in(const Key('part-1'), find.text('BP-FRONT · min 4 set · ৳4,200 each')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('inv-search')), 'rangs');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('part-1')), findsOneWidget);
    expect(find.byKey(const Key('part-2')), findsNothing);

    await tester.enterText(find.byKey(const Key('inv-search')), 'nothing like this');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('No parts match "nothing like this"'), findsOneWidget);
  });

  testWidgets('adds a part, moves stock in, out and by count, then archives it', (tester) async {
    final api = _stock();
    await _pump(tester, api);
    await tap(tester, find.text('Inventory'));

    // Add: checks, then a code that is already used, then success.
    await tap(tester, find.byKey(const Key('inv-add')));
    await tap(tester, find.byKey(const Key('part-save')));
    expect(find.text('Enter the part name.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('part-name')), 'Spark plug');
    await tester.enterText(find.byKey(const Key('part-sku')), 'bp-front');
    await tap(tester, find.byKey(const Key('part-save')));
    expect(find.text('Another part already uses this code.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('part-sku')), 'SP-NGK');
    await tap(tester, find.byKey(const Key('part-unit-box')));
    await tap(tester, find.byKey(const Key('part-unit-piece')));
    await tester.enterText(find.byKey(const Key('part-opening')), '10');
    await tester.enterText(find.byKey(const Key('part-minimum')), '4');
    await tester.enterText(find.byKey(const Key('part-cost')), '250');
    await tester.enterText(find.byKey(const Key('part-price')), '400');
    await tap(tester, find.byKey(const Key('part-save')));

    expect(find.text('Spark plug added'), findsOneWidget);
    final plug = api.stored.last;
    expect((plug.sku, plug.unit, plug.onHand, plug.minimum, plug.unitCost), ('SP-NGK', 'piece', 10.0, 4.0, 250.0));
    expect(_text(tester, Key('part-qty-${plug.id}')), '10');

    // Details.
    await tap(tester, find.byKey(Key('part-${plug.id}')));
    expect(_text(tester, const Key('part-on-hand')), '10');
    expect(find.text('Opening stock'), findsOneWidget);

    // Out: more than in stock is refused in the dialog.
    await tap(tester, find.byKey(const Key('part-stock-out')));
    expect(find.text('Stock out: Spark plug'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('movement-qty')), '12');
    await tap(tester, find.byKey(const Key('movement-save')));
    expect(find.text('Only 10 piece in stock.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('movement-qty')), '7');
    await tester.enterText(find.byKey(const Key('movement-note')), 'Sold over the counter');
    await tap(tester, find.byKey(const Key('movement-save')));
    expect(find.text('Low stock: 3 piece left'), findsOneWidget);
    expect(_text(tester, const Key('part-on-hand')), '3');
    expect(find.text('Sold over the counter'), findsOneWidget);
    expect(find.text('−7'), findsOneWidget);

    // In, with the cost prefilled and a supplier.
    await tap(tester, find.byKey(const Key('part-stock-in')));
    expect(find.widgetWithText(TextField, '250'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('movement-qty')), '5.5');
    await tester.enterText(find.byKey(const Key('movement-cost')), '230');
    await tester.enterText(find.byKey(const Key('movement-supplier')), 'NGK Bangladesh');
    await tap(tester, find.byKey(const Key('movement-save')));
    expect(find.text('Stock now 8.5 piece'), findsOneWidget);
    expect(api.lastMovement!.unitCost, 230);
    expect(api.stored.last.supplierName, 'NGK Bangladesh');
    expect(find.text('+5.5'), findsOneWidget);

    // Count: a reason is needed, and the same count is refused by the API.
    await tap(tester, find.byKey(const Key('part-adjust')));
    expect(find.widgetWithText(TextField, '8.5'), findsOneWidget); // starts at the current stock
    await tap(tester, find.byKey(const Key('movement-save')));
    expect(find.text('Say why the count changed.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('movement-note')), 'Recount');
    await tap(tester, find.byKey(const Key('movement-save')));
    expect(find.text('The stock is already 8.5 piece.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('movement-qty')), '6');
    await tester.enterText(find.byKey(const Key('movement-note')), 'Damaged box');
    await tap(tester, find.byKey(const Key('movement-save')));
    expect(_text(tester, const Key('part-on-hand')), '6');
    expect(find.text('Damaged box'), findsOneWidget);

    // The list follows.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_text(tester, Key('part-qty-${plug.id}')), '6');

    // Archive.
    await tap(tester, find.byKey(Key('part-${plug.id}')));
    await tap(tester, find.byKey(const Key('part-menu')));
    await tap(tester, find.text('Archive'));
    await tap(tester, find.byKey(const Key('part-archive-confirm')));
    expect(find.text('Spark plug archived'), findsOneWidget);
    expect(find.byKey(const Key('part-stock-in')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(Key('part-${plug.id}')), findsNothing);
    await tap(tester, find.byKey(const Key('inv-filter-archived')));
    expect(_in(Key('part-${plug.id}'), find.text('Archived')), findsOneWidget);
  });

  testWidgets('parts left over from a cancelled job can be returned, not taken', (tester) async {
    final inventory = _stock();
    final api = FakeBookingApi(
      role: 'garage_owner',
      inventory: inventory,
      bookings: [
        FakeBookingApi.sample(
          status: BookingStatus.cancelled,
          role: 'garage_owner',
          partsUsed: const [PartUsage(partId: 1, name: 'Front brake pads', unit: 'set', quantity: 3)],
        ),
      ],
    );
    await _pump(tester, inventory, bookings: api);
    await tap(tester, find.text('Bookings'));
    await tap(tester, find.text('History'));
    await tap(tester, find.text('Oil & filter change'));

    expect(find.byKey(const Key('parts-use')), findsNothing);
    await tap(tester, find.byKey(const Key('part-return-1')));
    await tap(tester, find.byKey(const Key('return-part-save')));
    expect(find.text('Returned 3 set of Front brake pads to stock'), findsOneWidget);
    expect(inventory.stored.first.onHand, 9); // 6 + 3
  });

  testWidgets('takes parts from stock for a job and returns the unused ones', (tester) async {
    final inventory = _stock();
    final bookings = FakeBookingApi(
      role: 'garage_owner',
      inventory: inventory,
      bookings: [FakeBookingApi.sample(status: BookingStatus.inProgress, role: 'garage_owner')],
    );
    await _pump(tester, inventory, bookings: bookings);
    expect(_in(const Key('home-low-stock'), find.text('2 parts need restocking')), findsOneWidget);
    await tap(tester, find.text('Bookings'));
    await tap(tester, find.textContaining('Upcoming').first);
    await tap(tester, find.text('Oil & filter change'));

    expect(find.text('Parts from stock'), findsOneWidget);
    expect(find.text('No parts taken from stock yet.'), findsOneWidget);

    await tap(tester, find.byKey(const Key('parts-use')));
    await tap(tester, find.byKey(const Key('use-part-save')));
    expect(find.text('Choose a part.'), findsOneWidget);
    await tap(tester, find.byKey(const Key('use-part-pick')));
    await tap(tester, find.text('Front brake pads (6 set)').last);
    await tester.enterText(find.byKey(const Key('use-part-qty')), '7');
    await tap(tester, find.byKey(const Key('use-part-save')));
    expect(find.text('Only 6 set in stock.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('use-part-qty')), '3');
    await tap(tester, find.byKey(const Key('use-part-save')));

    expect(find.text('Took 3 set of Front brake pads from stock'), findsOneWidget);
    expect(_in(const Key('part-used-1'), find.text('3 set')), findsOneWidget);
    expect(inventory.stored.first.onHand, 3);
    expect(inventory.movements[1]!.first.note, 'Used on SVS-2026-000001');

    // Return one set.
    await tap(tester, find.byKey(const Key('part-return-1')));
    expect(find.widgetWithText(TextField, '3'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('return-part-qty')), '4');
    await tap(tester, find.byKey(const Key('return-part-save')));
    expect(find.text('Taken for this job: 3 set.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('return-part-qty')), '1');
    await tap(tester, find.byKey(const Key('return-part-save')));
    expect(find.text('Returned 1 set of Front brake pads to stock'), findsOneWidget);
    expect(_in(const Key('part-used-1'), find.text('2 set')), findsOneWidget);
    expect(inventory.stored.first.onHand, 4);

    // The Home alert now counts the pads too (4 is the minimum).
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Home'));
    expect(_in(const Key('home-low-stock'), find.text('3 parts need restocking')), findsOneWidget);
  });

  testWidgets('the customer does not see stock use', (tester) async {
    final bookings = FakeBookingApi(bookings: [FakeBookingApi.sample(status: BookingStatus.inProgress)]);
    await _pump(tester, _stock(), bookings: bookings, role: UserRole.customer);
    await tap(tester, find.text('Bookings'));
    await tap(tester, find.text('Oil & filter change'));
    expect(find.text('Parts from stock'), findsNothing);
    expect(find.byKey(const Key('home-low-stock')), findsNothing);
  });
}
