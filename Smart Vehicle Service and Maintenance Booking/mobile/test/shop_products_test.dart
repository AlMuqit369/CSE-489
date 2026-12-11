import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/geo.dart';
import 'package:smart_vehicle_service/models/product.dart';
import 'package:smart_vehicle_service/widgets/product_widgets.dart';

import 'fakes.dart';
import 'features_test.dart' show pumpSignedIn, tap;

const _uttara = GeoPoint(23.8728, 90.3984);

/// Three products at Greenline (Dhanmondi) and one at its Uttara branch.
FakeProductApi _catalogue() => FakeProductApi(products: [
  FakeProductApi.make(1, 'Front brake pads', price: 4200, salePrice: 3900, category: ProductCategory.spareParts,
      description: 'Ceramic pads for Toyota Corolla.'),
  FakeProductApi.make(2, 'Engine oil 5W-30', price: 1200, salePrice: 1100, category: ProductCategory.oilsFluids),
  FakeProductApi.make(3, 'Car shampoo 500 ml', price: 450, salePrice: 399, category: ProductCategory.carCare,
      fewLeft: 3, shopId: 2, shopName: 'Greenline Uttara', shopLocation: _uttara),
  FakeProductApi.make(4, 'Wiper blade 22"', price: 900, category: ProductCategory.accessories, inStock: false),
]);

List<String> _names(WidgetTester tester) =>
    [for (final c in tester.widgetList<ProductCard>(find.byType(ProductCard))) c.product.name];

Future<void> _openShop(WidgetTester tester) =>
    tap(tester, find.descendant(of: find.byType(NavigationBar), matching: find.text('Shop')));

Future<void> _pickSort(WidgetTester tester, ProductSort sort) async {
  await tap(tester, find.byKey(const Key('shop-sort')));
  await tap(tester, find.byKey(Key('shop-sort-${sort.apiValue}')));
}

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 5000);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('customer browses the shop, filters, sorts by distance and contacts the shop', (tester) async {
    final links = FakeLinks();
    final location = FakeLocationService(here: const GeoPoint(23.8700, 90.4000)); // in Uttara
    await pumpSignedIn(tester, role: UserRole.customer, products: _catalogue(), links: links, location: location);
    await _tall(tester);

    expect(find.byKey(const Key('home-shop')), findsOneWidget);
    await _openShop(tester);
    expect(find.text('4 products · Newest'), findsOneWidget);
    expect(_names(tester), ['Wiper blade 22"', 'Car shampoo 500 ml', 'Engine oil 5W-30', 'Front brake pads']);
    expect(find.text('Out of stock'), findsOneWidget);
    expect(find.text('7% off'), findsOneWidget); // badge on the pads' photo

    // Category and "on sale".
    await tap(tester, find.byKey(const Key('shop-cat-oils_fluids')));
    expect(_names(tester), ['Engine oil 5W-30']);
    // "All" scrolled out of the chip row; tap brings it back.
    await tap(tester, find.byKey(const Key('shop-cat-all'), skipOffstage: false));
    await tap(tester, find.byKey(const Key('shop-on-sale')));
    expect(_names(tester), hasLength(3));
    await tap(tester, find.byKey(const Key('shop-on-sale')));

    // Near me: nearest shop first, with distances.
    await tap(tester, find.byKey(const Key('shop-near-me')));
    expect(location.calls, 1);
    expect(find.text('4 products · Nearest first'), findsOneWidget);
    expect(_names(tester).first, 'Car shampoo 500 ml');
    expect(find.descendant(of: find.byKey(const Key('product-distance-3')), matching: find.text('350 m away')),
        findsOneWidget);

    // Sort by price, then back.
    await _pickSort(tester, ProductSort.priceLow);
    expect(_names(tester), ['Car shampoo 500 ml', 'Wiper blade 22"', 'Engine oil 5W-30', 'Front brake pads']);
    await _pickSort(tester, ProductSort.discount);
    expect(_names(tester).first, 'Car shampoo 500 ml'); // 11% off

    // Product page: price, discount, stock, description, shop and contact.
    await tap(tester, find.byKey(const Key('product-1')));
    expect(find.byKey(const Key('product-name')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('product-price')), matching: find.text('৳3,900')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('product-price')), matching: find.text('৳4,200')), findsOneWidget);
    expect(find.text('7% off'), findsOneWidget);
    expect(find.text('In stock'), findsOneWidget);
    expect(find.text('Ceramic pads for Toyota Corolla.'), findsOneWidget);
    expect(find.byKey(const Key('product-shop-distance')), findsOneWidget);

    await tap(tester, find.byKey(const Key('product-whatsapp')));
    final wa = links.opened.last;
    expect(wa.host, 'wa.me');
    expect(wa.path, '/8801811111111');
    expect(wa.queryParameters['text'], contains('"Front brake pads" (৳3,900)'));
    await tap(tester, find.byKey(const Key('product-call')));
    expect(links.opened.last.toString(), 'tel:01811111111');
    await tap(tester, find.byKey(const Key('product-directions')));
    expect(links.opened.last.queryParameters['destination'], '23.7465,90.376');

    // A product with only a few left says so.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('product-3')));
    expect(find.text('Only 3 left'), findsOneWidget);
  });

  testWidgets('owner lists a part in the shop with a sale price and photos', (tester) async {
    final inventory = FakeInventoryApi(parts: [
      FakeInventoryApi.makePart(1, 'Air filter', onHand: 8, unitCost: 450, sellingPrice: 700),
    ]);
    final photos = FakePhotoPicker(photo: FakePhotoPicker.jpeg);
    await pumpSignedIn(tester, role: UserRole.garageOwner, inventory: inventory, photos: photos);
    await _tall(tester);
    await tap(tester, find.text('Inventory'));
    await tap(tester, find.byKey(const Key('part-1')));
    expect(find.text('Not in the shop'), findsOneWidget);

    // Edit: show in the shop, category, a sale price above the price is refused.
    await tap(tester, find.byKey(const Key('part-edit')));
    expect(find.byKey(const Key('part-sale-price')), findsNothing);
    await tap(tester, find.byKey(const Key('part-listed')));
    await tap(tester, find.byKey(const Key('part-category-spare_parts')));
    await tester.enterText(find.byKey(const Key('part-sale-price')), '800');
    await tap(tester, find.byKey(const Key('part-save')));
    expect(find.text('The sale price must be below the normal price.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('part-sale-price')), '630');
    await tester.pumpAndSettle();
    expect(find.text('10% off the normal price'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('part-description')), 'Paper air filter.');
    await tap(tester, find.byKey(const Key('part-save')));

    final saved = inventory.stored.single;
    expect(saved.listed, isTrue);
    expect(saved.salePrice, 630);
    expect(saved.category, ProductCategory.spareParts);
    expect(saved.description, 'Paper air filter.');
    expect(find.text('In the shop'), findsOneWidget);
    expect(find.text('10% off'), findsOneWidget);

    // Photos: the first is the cover; another can be made the cover; remove one.
    await tap(tester, find.byKey(const Key('part-add-photo')));
    expect(find.text('Photo added. It is the cover photo.'), findsOneWidget);
    expect(find.text('Cover'), findsOneWidget);
    await tap(tester, find.byKey(const Key('part-add-photo')));
    expect(inventory.uploaded, hasLength(2));
    expect(find.text('Photos (2 of 6) · tap one to change it'), findsOneWidget);
    await tap(tester, find.byKey(const Key('part-photo-2')));
    await tap(tester, find.byKey(const Key('photo-make-cover')));
    expect(find.text('Cover photo changed'), findsOneWidget);
    expect(inventory.stored.single.photos.first.id, 2);
    await tap(tester, find.byKey(const Key('part-photo-1')));
    await tap(tester, find.byKey(const Key('photo-remove')));
    expect(find.text('Photo removed'), findsOneWidget);
    expect(inventory.stored.single.photos.map((p) => p.id), [2]);

    // The list shows it is in the shop, and the "In the shop" filter finds it.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('In the shop · 10% off'), findsOneWidget);
    await tap(tester, find.byKey(const Key('inv-filter-listed')));
    expect(find.byKey(const Key('part-1')), findsOneWidget);
  });

  testWidgets('a part needs a price to be listed; photo problems are explained', (tester) async {
    final inventory = FakeInventoryApi(parts: [FakeInventoryApi.makePart(1, 'Seat cover', onHand: 2)]);
    final photos = FakePhotoPicker(error: 'Pick a JPEG, PNG or WebP photo.', hasCamera: true);
    await pumpSignedIn(tester, role: UserRole.garageOwner, inventory: inventory, photos: photos);
    await _tall(tester);
    await tap(tester, find.text('Inventory'));
    await tap(tester, find.byKey(const Key('inv-filter-listed')));
    expect(find.text('Nothing in the shop yet'), findsOneWidget);
    await tap(tester, find.byKey(const Key('inv-filter-all')));
    await tap(tester, find.byKey(const Key('part-1')));

    await tap(tester, find.byKey(const Key('part-edit')));
    await tap(tester, find.byKey(const Key('part-listed')));
    await tap(tester, find.byKey(const Key('part-save')));
    expect(find.text('Set a price to show this part in the shop.'), findsOneWidget);
    expect(inventory.stored.single.listed, isFalse);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // On a phone: camera or gallery; a bad file says why.
    await tap(tester, find.byKey(const Key('part-add-photo')));
    await tap(tester, find.byKey(const Key('photo-camera')));
    expect(photos.calls, [true]);
    expect(find.text('Pick a JPEG, PNG or WebP photo.'), findsOneWidget);
    expect(inventory.uploaded, isEmpty);
  });

  testWidgets("a garage's page shows its products and opens its shop", (tester) async {
    final garages = FakeGarageApi(others: [
      Garage(
        id: 1,
        name: 'Greenline Auto Care',
        businessPhone: '01811111111',
        address: 'Road 7, Dhanmondi',
        area: 'Dhanmondi',
        status: GarageStatus.verified,
        services: const [OfferedService(serviceId: 3, name: 'Car wash', startingPrice: 500)],
      ),
    ]);
    await pumpSignedIn(tester, role: UserRole.customer, garages: garages, products: _catalogue());
    await _tall(tester);
    await tap(tester, find.text('Garages'));
    await tap(tester, find.text('Greenline Auto Care'));

    expect(find.byKey(const Key('garage-products')), findsOneWidget);
    expect(find.text('See all 3'), findsOneWidget); // not the Uttara branch's shampoo
    await tap(tester, find.byKey(const Key('garage-all-products')));
    expect(find.text('Products at Greenline Auto Care'), findsOneWidget);
    expect(_names(tester), ['Wiper blade 22"', 'Engine oil 5W-30', 'Front brake pads']);
    expect(find.byKey(const Key('shop-near-me')), findsNothing);
  });
}
