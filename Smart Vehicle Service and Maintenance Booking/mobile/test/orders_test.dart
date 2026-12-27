import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/order.dart';
import 'package:smart_vehicle_service/state/cart_controller.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 4000);
  await tester.pumpAndSettle();
}

Finder _nav(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  final pads = FakeProductApi.make(7, 'Front brake pads', price: 4200, salePrice: 3900,
      delivery: const DeliveryTerms(offered: true, fee: 80, radiusKm: null));
  final oil = FakeProductApi.make(8, 'Engine oil 5W-30', price: 1200, fewLeft: 2,
      delivery: const DeliveryTerms(offered: true, fee: 80, radiusKm: null));
  final shampoo = FakeProductApi.make(9, 'Car shampoo 500 ml', price: 450, shopId: 2, shopName: 'Greenline - Uttara');

  testWidgets('customer adds to cart, checks out for delivery and pays online', (tester) async {
    final orders = FakeOrderApi(products: [pads, oil, shampoo]);
    await pumpSignedIn(tester, role: UserRole.customer, products: FakeProductApi(products: [pads, oil, shampoo]), orders: orders);
    await _tall(tester);

    await tap(tester, _nav('Shop'));
    await tap(tester, find.byKey(const Key('product-8')));
    expect(find.text('Delivery ৳80'), findsOneWidget);
    await tap(tester, find.byKey(const Key('product-add-to-cart')));
    await tap(tester, find.byKey(const Key('product-add-to-cart')));
    // Only 2 left: the button stops there.
    expect(find.text('All 2 left are in your cart'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('product-add-to-cart'))).onPressed, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('product-7')));
    await tap(tester, find.byKey(const Key('product-add-to-cart')));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('product-9')));
    await tap(tester, find.byKey(const Key('product-add-to-cart')));

    // The cart has two shops; one is checked out on its own.
    await tap(tester, find.byKey(const Key('cart-button')));
    expect(find.text('Items from different shops are ordered separately.'), findsOneWidget);
    expect(find.byKey(const Key('cart-shop-1')), findsOneWidget);
    expect(find.byKey(const Key('cart-shop-2')), findsOneWidget);
    expect(find.text('Pickup only'), findsOneWidget);
    expect(find.text('Items (3)'), findsOneWidget); // 2 oil + 1 pads
    await tap(tester, find.byKey(const Key('cart-checkout-1')));

    await tap(tester, find.byKey(const Key('checkout-delivery')));
    await tap(tester, find.byKey(const Key('checkout-place')));
    expect(find.text('Enter the delivery address.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('checkout-address')), 'Flat 4B, Road 2, Dhanmondi');
    await tap(tester, find.byKey(const Key('checkout-pay-online')));
    expect(find.text('৳80'), findsOneWidget); // delivery fee
    expect(find.text('Place order and pay ৳6,380'), findsOneWidget); // 2×1200 + 3900 + 80
    await tap(tester, find.byKey(const Key('checkout-place')));

    // Sandbox gateway: pay by card.
    expect(find.text('Sandbox payment'), findsOneWidget);
    await tap(tester, find.byKey(const Key('sandbox-via-card')));
    await tap(tester, find.byKey(const Key('sandbox-confirm')));
    final input = orders.placed.single;
    expect(input.fulfilment, Fulfilment.delivery);
    expect(input.payMethod, OrderPayMethod.online);
    expect(input.contactPhone, '01712345678');
    expect(input.lines.map((l) => (l.productId, l.quantity)), [(8, 2), (7, 1)]);

    // The order page is the receipt.
    expect(find.text('Receipt'), findsOneWidget);
    expect(find.text('Payment: Online · Card (sandbox)'), findsOneWidget);
    expect(find.text('Transaction SBX-TEST01'), findsOneWidget);
    expect(find.byKey(const Key('order-pay')), findsNothing);
    expect(find.text('Flat 4B, Road 2, Dhanmondi'), findsOneWidget);

    // The shop's items left the cart; the other shop's stayed.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cart-shop-1')), findsNothing);
    expect(find.byKey(const Key('cart-shop-2')), findsOneWidget);
  });

  testWidgets('pickup-only shop: delivery is off; a declined payment can be retried; cancel', (tester) async {
    final orders = FakeOrderApi(products: [shampoo]);
    await pumpSignedIn(tester, role: UserRole.customer, products: FakeProductApi(products: [shampoo]), orders: orders);
    await _tall(tester);

    await tap(tester, _nav('Shop'));
    await tap(tester, find.byKey(const Key('product-9')));
    await tap(tester, find.byKey(const Key('product-add-to-cart')));
    await tap(tester, find.byKey(const Key('cart-button')));
    await tap(tester, find.byKey(const Key('cart-checkout-2')));
    expect(find.text('This shop does not deliver'), findsOneWidget);
    await tap(tester, find.byKey(const Key('checkout-delivery')));
    expect(find.byKey(const Key('checkout-address')), findsNothing);

    await tap(tester, find.byKey(const Key('checkout-pay-online')));
    await tap(tester, find.byKey(const Key('checkout-place')));
    await tap(tester, find.byKey(const Key('sandbox-fail')));
    expect(find.text('Order summary'), findsOneWidget);
    expect(find.text('Not paid yet'), findsOneWidget);
    await tap(tester, find.byKey(const Key('order-pay')));
    await tap(tester, find.byKey(const Key('sandbox-confirm')));
    expect(find.text('Receipt'), findsOneWidget);

    await tap(tester, find.byKey(const Key('order-cancel')));
    await tap(tester, find.text('Cancel order').last);
    expect(find.text('Refunded'), findsOneWidget);
    expect(find.textContaining('was refunded (sandbox)'), findsOneWidget);
    expect(orders.orders.single.status, OrderStatus.cancelled);

    // My orders lists it under Cancelled.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, _nav('Home'));
    await tap(tester, find.byKey(const Key('home-orders')));
    expect(find.text('No active orders'), findsOneWidget);
    await tap(tester, find.text('Cancelled'));
    expect(find.text('Car shampoo 500 ml'), findsOneWidget);
  });

  testWidgets('trying again after a lost answer does not order twice', (tester) async {
    final orders = FakeOrderApi(products: [shampoo])..loseNextAnswer = true;
    await pumpSignedIn(tester, role: UserRole.customer, products: FakeProductApi(products: [shampoo]), orders: orders);
    await _tall(tester);

    await tap(tester, _nav('Shop'));
    await tap(tester, find.byKey(const Key('product-9')));
    await tap(tester, find.byKey(const Key('product-add-to-cart')));
    await tap(tester, find.byKey(const Key('cart-button')));
    await tap(tester, find.byKey(const Key('cart-checkout-2')));
    await tap(tester, find.byKey(const Key('checkout-place')));
    expect(find.textContaining('took too long'), findsOneWidget);

    // Leaves the page, comes back and tries again.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('cart-checkout-2')));
    await tap(tester, find.byKey(const Key('checkout-place')));
    expect(find.text('Order summary'), findsOneWidget);
    expect(orders.requestIds, hasLength(2));
    expect(orders.requestIds.toSet(), hasLength(1));
    expect(orders.orders, hasLength(1));
  });

  test('a changed checkout gets a new request id', () {
    final cart = CartController();
    CheckoutInput input(int quantity) => CheckoutInput(
      shopId: 2,
      lines: [CheckoutLine(9, quantity)],
      fulfilment: Fulfilment.pickup,
      payMethod: OrderPayMethod.cash,
      contactPhone: '01712345678',
    );
    final first = cart.checkoutId(input(1));
    expect(first, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(cart.checkoutId(input(1)), first);
    final second = cart.checkoutId(input(2));
    expect(second, isNot(first));
    // Once it is placed, buying the same again is a new order.
    cart.clearShop(2);
    expect(cart.checkoutId(input(2)), isNot(second));
  });

  testWidgets('an unpaid online order shows when it closes, and that it closed by itself', (tester) async {
    Map<String, dynamic> json(String status, String? payBy) => {
      'id': 1, 'order_code': 'ORD-2026-00001', 'status': status, 'fulfilment': 'pickup',
      'items_total': 450, 'delivery_fee': 0, 'total_amount': 450, 'contact_phone': '01712345678',
      'payment': {'method': 'online_sandbox', 'status': 'unpaid', 'pay_by': payBy},
      'cancel_reason': status == 'cancelled' ? 'Not paid within 30 minutes' : null,
      'cancelled_by': null,
      'garage': {'id': 2, 'name': 'Greenline - Uttara'},
    };
    final orders = FakeOrderApi();
    orders.orders.add(ShopOrder.fromJson(json('placed', '2026-12-11T15:05:00')));
    await pumpSignedIn(tester, role: UserRole.customer, orders: orders);
    await _tall(tester);
    await tap(tester, find.byKey(const Key('home-orders')));
    await tap(tester, find.text('ORD-2026-00001').first);
    expect(find.textContaining('not paid by 3:05 PM'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    orders.orders[0] = ShopOrder.fromJson(json('cancelled', null));
    await tap(tester, find.text('Cancelled'));
    await tap(tester, find.text('ORD-2026-00001').first);
    expect(find.textContaining('Cancelled automatically: Not paid within 30 minutes'), findsOneWidget);
    expect(find.byKey(const Key('order-pay-by')), findsNothing);
  });

  testWidgets('shop owner confirms, records cash and hands over an order', (tester) async {
    final orders = FakeOrderApi(shopSide: true);
    final o = orders.seed(items: [('Front brake pads', 3900, 2), ('Oil filter', 550, 1)]);
    await pumpSignedIn(tester, role: UserRole.garageOwner, orders: orders);
    await _tall(tester);

    expect(find.text('1 new shop order to confirm'), findsOneWidget);
    await tap(tester, find.byKey(const Key('home-shop-orders')));
    expect(find.text('Rina Akter'), findsOneWidget);
    expect(find.text('Front brake pads + 1 more'), findsOneWidget);
    expect(find.text('Cash · not paid yet'), findsOneWidget);
    await tap(tester, find.byKey(Key('order-${o.id}')));

    expect(find.text('Customer phone: 01799999999'), findsOneWidget);
    expect(find.byKey(const Key('order-cash')), findsNothing); // confirm first
    await tap(tester, find.text('Confirm order'));
    await tap(tester, find.text('Mark ready for pickup'));
    expect(find.text('Record the cash first.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('order-next'))).onPressed, isNull);
    await tap(tester, find.byKey(const Key('order-cash')));
    expect(find.text('Receipt'), findsOneWidget);
    await tap(tester, find.text('Mark picked up'));
    expect(orders.orders.single.status, OrderStatus.completed);
    expect(find.text('Picked up'), findsWidgets);
    expect(find.byKey(const Key('order-next')), findsNothing);
    expect(find.byKey(const Key('order-cancel')), findsNothing);
  });

  testWidgets('shop owner must give a reason to cancel, and sets up delivery', (tester) async {
    final orders = FakeOrderApi(shopSide: true);
    final o = orders.seed(items: [('Engine oil 5W-30', 1100, 3)], fulfilment: Fulfilment.delivery, fee: 80);
    final garages = FakeGarageApi(
      mine: const Garage(
        id: 1,
        name: 'Greenline Auto Care',
        businessPhone: '01811111111',
        address: 'House 21, Road 7, Dhanmondi',
        status: GarageStatus.verified,
      ),
    );
    await pumpSignedIn(tester, role: UserRole.garageOwner, orders: orders, garages: garages);
    await _tall(tester);

    await tap(tester, find.byKey(const Key('home-shop-orders')));
    await tap(tester, find.byKey(Key('order-${o.id}')));
    expect(find.text('Home delivery'), findsOneWidget);
    await tap(tester, find.byKey(const Key('order-cancel')));
    await tap(tester, find.text('Cancel order').last);
    expect(find.text('Enter a reason.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Out of stock today');
    await tap(tester, find.text('Cancel order').last);
    expect(orders.orders.single.cancelReason, 'Out of stock today');
    expect(find.textContaining('Out of stock today'), findsWidgets);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, _nav('My garage'));
    expect(find.text('Pickup only'), findsOneWidget);
    await tap(tester, find.byKey(const Key('garage-delivery')));
    await tap(tester, find.byKey(const Key('delivery-offered')));
    await tester.enterText(find.byKey(const Key('delivery-fee')), '60');
    await tester.enterText(find.byKey(const Key('delivery-radius')), '300');
    await tap(tester, find.byKey(const Key('delivery-save')));
    expect(find.text('Enter 1 to 200 km, or leave it empty.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('delivery-radius')), '10');
    await tap(tester, find.byKey(const Key('delivery-save')));
    expect(garages.savedDelivery?.fee, 60);
    expect(garages.savedDelivery?.radiusKm, 10);
    expect(find.text('Delivery ৳60 · up to 10 km'), findsOneWidget);
  });
}
