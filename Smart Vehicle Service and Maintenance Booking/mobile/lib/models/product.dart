import 'package:flutter/material.dart';

import '../config/api_config.dart';
import 'geo.dart';
import 'order.dart';

double? _optNum(Object? v) => (v as num?)?.toDouble();

/// Shop categories (the API stores the [apiValue]).
enum ProductCategory {
  spareParts('spare_parts', 'Spare parts', Icons.settings_outlined),
  oilsFluids('oils_fluids', 'Oil & fluids', Icons.water_drop_outlined),
  tyresWheels('tyres_wheels', 'Tyres & wheels', Icons.trip_origin),
  batteries('batteries', 'Batteries', Icons.battery_charging_full_outlined),
  electrical('electrical', 'Electrical', Icons.electrical_services_outlined),
  accessories('accessories', 'Accessories', Icons.auto_awesome_outlined),
  carCare('car_care', 'Car care', Icons.local_car_wash_outlined),
  other('other', 'Other', Icons.category_outlined);

  const ProductCategory(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static ProductCategory? fromApi(String? v) {
    for (final c in values) {
      if (c.apiValue == v) return c;
    }
    return null;
  }
}

/// A photo of a listed part. [url] is the path the API serves it at.
class ProductPhoto {
  const ProductPhoto({required this.id, required this.url});

  final int id;
  final String url;

  /// The full address, on the same server as the API.
  String get fullUrl => Uri.parse(ApiConfig.baseUrl).resolve(url).toString();

  factory ProductPhoto.fromJson(Map<String, dynamic> json) =>
      ProductPhoto(id: (json['id'] as num).toInt(), url: json['url'] as String? ?? '');

  static List<ProductPhoto> listFrom(Object? v) =>
      (v as List? ?? const []).map((p) => ProductPhoto.fromJson(p as Map<String, dynamic>)).toList();
}

/// "7% off" style percentage, null without a sale price.
int? discountPercent(double? price, double? salePrice) {
  if (price == null || salePrice == null || price <= 0 || salePrice >= price) return null;
  return ((price - salePrice) / price * 100).round();
}

/// The shop selling a product.
class ProductShop {
  const ProductShop({
    required this.id,
    required this.name,
    this.area,
    this.address,
    this.phone,
    this.whatsApp,
    this.location,
    this.distanceKm,
    this.rating = 0,
    this.reviewCount = 0,
    this.delivery = const DeliveryTerms.none(),
  });

  final int id;
  final String name;
  final String? area;
  final String? address;
  final String? phone;
  final String? whatsApp;
  final GeoPoint? location;
  final double? distanceKm;
  final double rating;
  final int reviewCount;
  final DeliveryTerms delivery;

  String? get distanceLabel => distanceKm == null ? null : '${formatDistance(distanceKm!)} away';

  factory ProductShop.fromJson(Map<String, dynamic> json) {
    final lat = _optNum(json['latitude']);
    final lng = _optNum(json['longitude']);
    return ProductShop(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      area: json['area'] as String?,
      address: json['address'] as String?,
      phone: json['business_phone'] as String?,
      whatsApp: json['whatsapp_number'] as String?,
      location: lat == null || lng == null ? null : GeoPoint(lat, lng),
      distanceKm: _optNum(json['distance_km']),
      rating: _optNum(json['average_rating']) ?? 0,
      reviewCount: (json['review_count'] as num?)?.toInt() ?? 0,
      delivery: DeliveryTerms.fromJson(json),
    );
  }
}

/// A part a verified shop listed for sale, as customers see it.
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.price,
    required this.shop,
    this.salePrice,
    this.description,
    this.category,
    this.unit = 'piece',
    this.inStock = true,
    this.fewLeft,
    this.photos = const [],
  });

  final int id;
  final String name;
  final double price;
  final double? salePrice;
  final String? description;
  final ProductCategory? category;
  final String unit;
  final bool inStock;

  /// How many are left when only a few are (else null).
  final double? fewLeft;
  final List<ProductPhoto> photos;
  final ProductShop shop;

  double get finalPrice => salePrice ?? price;
  int? get discount => discountPercent(price, salePrice);
  ProductPhoto? get cover => photos.isEmpty ? null : photos.first;

  /// "In stock", "Only 3 left" or "Out of stock".
  String get stockLabel {
    if (!inStock) return 'Out of stock';
    final left = fewLeft;
    if (left != null) return 'Only ${left == left.roundToDouble() ? left.toInt() : left} left';
    return 'In stock';
  }

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    price: _optNum(json['price']) ?? 0,
    salePrice: _optNum(json['sale_price']),
    description: json['description'] as String?,
    category: ProductCategory.fromApi(json['category'] as String?),
    unit: json['unit'] as String? ?? 'piece',
    inStock: json['in_stock'] as bool? ?? true,
    fewLeft: _optNum(json['few_left']),
    photos: ProductPhoto.listFrom(json['photos']),
    shop: ProductShop.fromJson(json['garage'] as Map<String, dynamic>),
  );
}

/// Orders for the shop list.
enum ProductSort {
  nearest('nearest', 'Nearest first'),
  newest('newest', 'Newest'),
  priceLow('price_low', 'Price: low to high'),
  priceHigh('price_high', 'Price: high to low'),
  discount('discount', 'Biggest discount');

  const ProductSort(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static ProductSort fromApi(String? v) => values.firstWhere((s) => s.apiValue == v, orElse: () => newest);
}

/// A photo picked on the phone, ready to upload.
class PickedPhoto {
  const PickedPhoto(this.bytes, this.contentType);

  final List<int> bytes;

  /// image/jpeg, image/png or image/webp.
  final String contentType;

  /// The type from the file's first bytes, or null when it is not a JPEG, PNG or WebP.
  static String? typeOf(List<int> b) {
    if (b.length < 12) return null;
    if (b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff) return 'image/jpeg';
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4e && b[3] == 0x47) return 'image/png';
    if (String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }
}
