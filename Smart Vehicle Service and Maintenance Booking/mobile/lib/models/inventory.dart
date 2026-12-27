import 'package:flutter/material.dart';

import 'product.dart';

import '../theme/app_theme.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
double? _optNum(Object? v) => (v as num?)?.toDouble();
DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// 6 -> "6", 4.5 -> "4.5", 2.25 -> "2.25".
String formatQty(double q) {
  if (q == q.roundToDouble()) return q.toInt().toString();
  final s = q.toStringAsFixed(2);
  return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
}

/// Whether a part needs restocking (worked out by the API).
enum StockStatus {
  ok('ok', 'In stock', AppColors.primary, Icons.check_circle_outline),
  low('low', 'Low stock', AppColors.pending, Icons.trending_down),
  out('out', 'Out of stock', AppColors.error, Icons.remove_shopping_cart_outlined);

  const StockStatus(this.apiValue, this.label, this.color, this.icon);

  final String apiValue;
  final String label;
  final Color color;
  final IconData icon;

  static StockStatus fromApi(String? v) => values.firstWhere((s) => s.apiValue == v, orElse: () => ok);
}

/// A spare part in the garage's stock.
class Part {
  const Part({
    required this.id,
    required this.name,
    required this.unit,
    required this.onHand,
    this.minimum = 0,
    this.sku,
    this.unitCost,
    this.sellingPrice,
    this.supplierName,
    this.supplierPhone,
    this.active = true,
    this.status = StockStatus.ok,
    this.stockValue,
    this.lastMovementAt,
    this.listed = false,
    this.salePrice,
    this.category,
    this.description,
    this.photos = const [],
  });

  final int id;
  final String name;
  final String unit;
  final double onHand;
  final double minimum;
  final String? sku;
  final double? unitCost;
  final double? sellingPrice;
  final String? supplierName;
  final String? supplierPhone;
  final bool active;
  final StockStatus status;
  final double? stockValue;
  final DateTime? lastMovementAt;

  /// Shown to customers in the shop (when the garage is verified).
  final bool listed;

  /// A discounted price below [sellingPrice].
  final double? salePrice;
  final ProductCategory? category;
  final String? description;

  /// Shop photos, cover first.
  final List<ProductPhoto> photos;

  int? get discount => discountPercent(sellingPrice, salePrice);

  /// "4.5 litre"
  String qty(double q) => '${formatQty(q)} $unit';

  bool get needsRestock => status != StockStatus.ok;

  factory Part.fromJson(Map<String, dynamic> json) => Part(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    unit: json['unit'] as String? ?? 'piece',
    onHand: _num(json['quantity_on_hand']),
    minimum: _num(json['minimum_quantity']),
    sku: json['sku'] as String?,
    unitCost: _optNum(json['unit_cost']),
    sellingPrice: _optNum(json['selling_price']),
    supplierName: json['supplier_name'] as String?,
    supplierPhone: json['supplier_phone'] as String?,
    active: json['is_active'] as bool? ?? true,
    status: StockStatus.fromApi(json['stock_status'] as String?),
    stockValue: _optNum(json['stock_value']),
    lastMovementAt: _time(json['last_movement_at']),
    listed: json['is_listed'] as bool? ?? false,
    salePrice: _optNum(json['sale_price']),
    category: ProductCategory.fromApi(json['category'] as String?),
    description: json['description'] as String?,
    photos: ProductPhoto.listFrom(json['photos']),
  );
}

/// What the owner sends when adding or editing a part.
class PartInput {
  const PartInput({
    required this.name,
    this.sku = '',
    this.unit = 'piece',
    this.minimum = 0,
    this.unitCost,
    this.sellingPrice,
    this.supplierName = '',
    this.supplierPhone = '',
    this.openingQuantity = 0,
    this.active,
    this.listed = false,
    this.salePrice,
    this.category,
    this.description = '',
  });

  /// The part as it is, to change only [active] (archive or restore).
  factory PartInput.from(Part p, {bool? active}) => PartInput(
    name: p.name,
    sku: p.sku ?? '',
    unit: p.unit,
    minimum: p.minimum,
    unitCost: p.unitCost,
    sellingPrice: p.sellingPrice,
    supplierName: p.supplierName ?? '',
    supplierPhone: p.supplierPhone ?? '',
    active: active,
    listed: p.listed,
    salePrice: p.salePrice,
    category: p.category,
    description: p.description ?? '',
  );

  final String name;
  final String sku;
  final String unit;
  final double minimum;
  final double? unitCost;
  final double? sellingPrice;
  final String supplierName;
  final String supplierPhone;

  /// Only used when adding.
  final double openingQuantity;

  /// Set to archive (false) or restore (true) the part.
  final bool? active;

  /// The shop listing.
  final bool listed;
  final double? salePrice;
  final ProductCategory? category;
  final String description;

  Map<String, dynamic> toJson() => {
    'name': name.trim(),
    'sku': sku.trim(),
    'unit': unit.trim(),
    'minimum_quantity': minimum,
    'unit_cost': unitCost,
    'selling_price': sellingPrice,
    'supplier_name': supplierName.trim(),
    'supplier_phone': supplierPhone.trim(),
    'opening_quantity': openingQuantity,
    'is_active': ?active,
    'is_listed': listed,
    'sale_price': salePrice,
    'category': category?.apiValue,
    'description': description.trim(),
  };
}

/// Totals for the inventory screen and the low-stock alert.
class InventorySummary {
  const InventorySummary({this.parts = 0, this.lowStock = 0, this.outOfStock = 0, this.stockValue = 0});

  final int parts;
  final int lowStock;
  final int outOfStock;
  final double stockValue;

  /// Parts that are low or out.
  int get needRestock => lowStock + outOfStock;

  factory InventorySummary.fromJson(Map<String, dynamic> json) => InventorySummary(
    parts: (json['parts'] as num?)?.toInt() ?? 0,
    lowStock: (json['low_stock'] as num?)?.toInt() ?? 0,
    outOfStock: (json['out_of_stock'] as num?)?.toInt() ?? 0,
    stockValue: _num(json['stock_value']),
  );
}

enum PartFilter {
  all('all', 'All'),
  low('low', 'Needs restock'),
  listed('listed', 'In the shop'),
  archived('archived', 'Archived');

  const PartFilter(this.apiValue, this.label);

  final String apiValue;
  final String label;
}

/// One page of the inventory list.
class InventoryList {
  const InventoryList({this.parts = const [], this.summary = const InventorySummary(), this.canManage = false});

  final List<Part> parts;
  final InventorySummary summary;

  /// False for mechanics, who can only look parts up.
  final bool canManage;

  factory InventoryList.fromJson(Map<String, dynamic> json) => InventoryList(
    parts: (json['parts'] as List? ?? const []).map((p) => Part.fromJson(p as Map<String, dynamic>)).toList(),
    summary: InventorySummary.fromJson(json['summary'] as Map<String, dynamic>? ?? const {}),
    canManage: json['can_manage'] as bool? ?? false,
  );
}

enum MovementType {
  stockIn('stock_in', 'Stock in', Icons.add_box_outlined),
  stockOut('stock_out', 'Stock out', Icons.outbox_outlined),
  adjustment('adjustment', 'Count adjusted', Icons.tune);

  const MovementType(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static MovementType fromApi(String? v) => values.firstWhere((t) => t.apiValue == v, orElse: () => adjustment);
}

/// One line of a part's stock ledger.
class StockMovement {
  const StockMovement({
    required this.id,
    required this.type,
    required this.quantity,
    required this.quantityAfter,
    this.unitCost,
    this.supplierName,
    this.note,
    this.bookingId,
    this.bookingCode,
    this.recordedBy,
    this.createdAt,
  });

  final int id;
  final MovementType type;

  /// Signed: positive came in, negative went out.
  final double quantity;
  final double quantityAfter;
  final double? unitCost;
  final String? supplierName;
  final String? note;
  final int? bookingId;
  final String? bookingCode;
  final String? recordedBy;
  final DateTime? createdAt;

  factory StockMovement.fromJson(Map<String, dynamic> json) => StockMovement(
    id: (json['id'] as num).toInt(),
    type: MovementType.fromApi(json['type'] as String?),
    quantity: _num(json['quantity']),
    quantityAfter: _num(json['quantity_after']),
    unitCost: _optNum(json['unit_cost']),
    supplierName: json['supplier_name'] as String?,
    note: json['note'] as String?,
    bookingId: (json['booking_id'] as num?)?.toInt(),
    bookingCode: json['booking_code'] as String?,
    recordedBy: json['recorded_by'] as String?,
    createdAt: _time(json['created_at']),
  );
}

/// A stock change the owner records. Stock in/out use [quantity];
/// an adjustment uses [countedQuantity] and needs a [note].
class MovementInput {
  const MovementInput({
    required this.type,
    this.quantity,
    this.countedQuantity,
    this.unitCost,
    this.supplierName = '',
    this.note = '',
  });

  final MovementType type;
  final double? quantity;
  final double? countedQuantity;
  final double? unitCost;
  final String supplierName;
  final String note;

  Map<String, dynamic> toJson() => {
    'type': type.apiValue,
    'quantity': ?quantity,
    'counted_quantity': ?countedQuantity,
    'unit_cost': ?unitCost,
    if (supplierName.trim().isNotEmpty) 'supplier_name': supplierName.trim(),
    'note': note.trim(),
  };
}

/// A part taken from stock for a booking (net of returns).
class PartUsage {
  const PartUsage({required this.partId, required this.name, required this.unit, required this.quantity, this.sku});

  final int partId;
  final String name;
  final String unit;
  final double quantity;
  final String? sku;

  String get qtyText => '${formatQty(quantity)} $unit';

  factory PartUsage.fromJson(Map<String, dynamic> json) => PartUsage(
    partId: (json['part_id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    unit: json['unit'] as String? ?? 'piece',
    quantity: _num(json['quantity']),
    sku: json['sku'] as String?,
  );
}

/// Common units, offered as quick picks.
const partUnits = ['piece', 'set', 'pair', 'litre', 'box', 'metre', 'kg'];
