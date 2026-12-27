import 'geo.dart';

double _num(Object? v) => v == null ? 0 : (v as num).toDouble();
double? _optNum(Object? v) => v == null ? null : (v as num).toDouble();
DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// Whether a shop delivers orders, its fee and how far it goes.
class DeliveryTerms {
  const DeliveryTerms({this.offered = false, this.fee = 0, this.radiusKm});

  const DeliveryTerms.none() : offered = false, fee = 0, radiusKm = null;

  final bool offered;
  final double fee;

  /// null: no distance limit.
  final double? radiusKm;

  factory DeliveryTerms.fromJson(Map<String, dynamic> json) => DeliveryTerms(
    offered: json['offers_delivery'] as bool? ?? false,
    fee: _num(json['delivery_fee']),
    radiusKm: _optNum(json['delivery_radius_km']),
  );

  Map<String, dynamic> toJson() => {
    'offers_delivery': offered,
    'delivery_fee': fee,
    'delivery_radius_km': radiusKm,
  };
}

enum OrderStatus {
  placed('placed', 'Placed'),
  confirmed('confirmed', 'Confirmed'),
  ready('ready', 'Ready for pickup'),
  outForDelivery('out_for_delivery', 'Out for delivery'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled');

  const OrderStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  bool get isActive => this != completed && this != cancelled;

  static OrderStatus? fromApi(String? v) => values.where((s) => s.apiValue == v).firstOrNull;
}

enum Fulfilment {
  pickup('pickup', 'Pickup at the shop'),
  delivery('delivery', 'Home delivery');

  const Fulfilment(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static Fulfilment fromApi(String? v) => v == 'delivery' ? delivery : pickup;
}

/// How the customer pays: cash to the shop or online (sandbox).
enum OrderPayMethod {
  cash('cash'),
  online('online_sandbox');

  const OrderPayMethod(this.apiValue);

  final String apiValue;

  static OrderPayMethod fromApi(String? v) => v == 'online_sandbox' ? online : cash;
}

enum OrderPayStatus {
  unpaid('unpaid', 'Not paid yet'),
  paid('paid', 'Paid'),
  refunded('refunded', 'Refunded');

  const OrderPayStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static OrderPayStatus fromApi(String? v) => values.firstWhere((s) => s.apiValue == v, orElse: () => unpaid);
}

/// Online payment channel in the sandbox gateway.
enum OnlinePayVia {
  mobileBanking('mobile_banking', 'Mobile banking'),
  card('card', 'Card');

  const OnlinePayVia(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static OnlinePayVia? fromApi(String? v) => values.where((s) => s.apiValue == v).firstOrNull;
}

class OrderPayment {
  const OrderPayment({required this.method, required this.status, this.via, this.reference, this.paidAt, this.payBy});

  final OrderPayMethod method;
  final OrderPayStatus status;
  final OnlinePayVia? via;
  final String? reference;
  final DateTime? paidAt;

  /// When an unpaid online order closes by itself; null when it won't.
  final DateTime? payBy;

  bool get isPaid => status == OrderPayStatus.paid;

  /// "Cash", "Online · Card (sandbox)".
  String get methodLabel => method == OrderPayMethod.cash
      ? 'Cash'
      : via == null
          ? 'Online (sandbox)'
          : 'Online · ${via!.label} (sandbox)';

  factory OrderPayment.fromJson(Map<String, dynamic> json) => OrderPayment(
    method: OrderPayMethod.fromApi(json['method'] as String?),
    status: OrderPayStatus.fromApi(json['status'] as String?),
    via: OnlinePayVia.fromApi(json['paid_via'] as String?),
    reference: json['reference'] as String?,
    paidAt: _time(json['paid_at']),
    payBy: _time(json['pay_by']),
  );
}

class OrderItem {
  const OrderItem({
    required this.name,
    required this.unit,
    required this.unitPrice,
    required this.originalPrice,
    required this.quantity,
    required this.lineTotal,
    this.productId,
    this.discount,
  });

  final int? productId;
  final String name;
  final String unit;
  final double unitPrice;
  final double originalPrice;
  final int quantity;
  final double lineTotal;
  final int? discount;

  factory OrderItem.fromJson(Map<String, dynamic> json) => OrderItem(
    productId: (json['product_id'] as num?)?.toInt(),
    name: json['name'] as String? ?? '',
    unit: json['unit'] as String? ?? 'piece',
    unitPrice: _num(json['unit_price']),
    originalPrice: _num(json['original_price']),
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    lineTotal: _num(json['line_total']),
    discount: (json['discount_percent'] as num?)?.toInt(),
  );
}

class OrderHistoryEntry {
  const OrderHistoryEntry({required this.status, this.note, this.by, this.at});

  final OrderStatus? status;
  final String? note;
  final String? by;
  final DateTime? at;

  factory OrderHistoryEntry.fromJson(Map<String, dynamic> json) => OrderHistoryEntry(
    status: OrderStatus.fromApi(json['status'] as String?),
    note: json['note'] as String?,
    by: json['by'] as String?,
    at: _time(json['created_at']),
  );
}

/// What the signed-in user can do with the order now (worked out by the API).
class OrderActions {
  const OrderActions({
    this.canPay = false,
    this.canCancel = false,
    this.nextStatus,
    this.canComplete = false,
    this.canMarkCash = false,
  });

  /// Customer: pay online (sandbox).
  final bool canPay;
  final bool canCancel;

  /// Shop: the next step (confirmed, ready, out for delivery or completed).
  final OrderStatus? nextStatus;

  /// Shop: completing is allowed (the order is paid).
  final bool canComplete;
  final bool canMarkCash;

  factory OrderActions.fromJson(Map<String, dynamic>? json) => json == null
      ? const OrderActions()
      : OrderActions(
          canPay: json['can_pay'] as bool? ?? false,
          canCancel: json['can_cancel'] as bool? ?? false,
          nextStatus: OrderStatus.fromApi(json['next_status'] as String?),
          canComplete: json['can_complete'] as bool? ?? false,
          canMarkCash: json['can_mark_cash'] as bool? ?? false,
        );
}

/// The shop an order is from.
class OrderShop {
  const OrderShop({required this.id, required this.name, this.area, this.address, this.phone, this.whatsApp, this.location});

  final int id;
  final String name;
  final String? area;
  final String? address;
  final String? phone;
  final String? whatsApp;
  final GeoPoint? location;

  factory OrderShop.fromJson(Map<String, dynamic> json) {
    final lat = _optNum(json['latitude']);
    final lng = _optNum(json['longitude']);
    return OrderShop(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      area: json['area'] as String?,
      address: json['address'] as String?,
      phone: json['business_phone'] as String?,
      whatsApp: json['whatsapp_number'] as String?,
      location: lat == null || lng == null ? null : GeoPoint(lat, lng),
    );
  }
}

/// A customer's order from one shop.
class ShopOrder {
  const ShopOrder({
    required this.id,
    required this.code,
    required this.status,
    required this.fulfilment,
    required this.itemsTotal,
    required this.deliveryFee,
    required this.total,
    required this.payment,
    required this.shop,
    required this.customerName,
    required this.contactPhone,
    this.deliveryAddress,
    this.deliveryLocation,
    this.note,
    this.cancelReason,
    this.cancelledByShop = false,
    this.cancelledAutomatically = false,
    this.itemCount = 0,
    this.unitCount = 0,
    this.firstItem,
    this.items = const [],
    this.history = const [],
    this.actions = const OrderActions(),
    this.createdAt,
    this.completedAt,
  });

  final int id;
  final String code;
  final OrderStatus status;
  final Fulfilment fulfilment;
  final double itemsTotal;
  final double deliveryFee;
  final double total;
  final OrderPayment payment;
  final OrderShop shop;
  final String customerName;
  final String contactPhone;
  final String? deliveryAddress;
  final GeoPoint? deliveryLocation;
  final String? note;
  final String? cancelReason;
  final bool cancelledByShop;

  /// Closed by the server because it was not paid in time.
  final bool cancelledAutomatically;
  final int itemCount;
  final int unitCount;
  final String? firstItem;

  /// Lines and history come with the full order (not in lists).
  final List<OrderItem> items;
  final List<OrderHistoryEntry> history;
  final OrderActions actions;
  final DateTime? createdAt;
  final DateTime? completedAt;

  /// "Front brake pads + 1 more".
  String get summary {
    final first = firstItem ?? (items.isEmpty ? 'Order' : items.first.name);
    final more = (items.isEmpty ? itemCount : items.length) - 1;
    return more > 0 ? '$first + $more more' : first;
  }

  /// The shop status a customer reads, e.g. "Ready for pickup".
  String get statusLabel => status == OrderStatus.completed
      ? (fulfilment == Fulfilment.pickup ? 'Picked up' : 'Delivered')
      : status.label;

  factory ShopOrder.fromJson(Map<String, dynamic> json) {
    final lat = _optNum(json['delivery_latitude']);
    final lng = _optNum(json['delivery_longitude']);
    return ShopOrder(
      id: (json['id'] as num).toInt(),
      code: json['order_code'] as String? ?? '',
      status: OrderStatus.fromApi(json['status'] as String?) ?? OrderStatus.placed,
      fulfilment: Fulfilment.fromApi(json['fulfilment'] as String?),
      itemsTotal: _num(json['items_total']),
      deliveryFee: _num(json['delivery_fee']),
      total: _num(json['total_amount']),
      payment: OrderPayment.fromJson(json['payment'] as Map<String, dynamic>? ?? const {}),
      shop: OrderShop.fromJson(json['garage'] as Map<String, dynamic>),
      customerName: (json['customer'] as Map<String, dynamic>?)?['name'] as String? ?? '',
      contactPhone: json['contact_phone'] as String? ?? '',
      deliveryAddress: json['delivery_address'] as String?,
      deliveryLocation: lat == null || lng == null ? null : GeoPoint(lat, lng),
      note: json['customer_note'] as String?,
      cancelReason: json['cancel_reason'] as String?,
      cancelledByShop: json['cancelled_by'] == 'shop',
      cancelledAutomatically: json['status'] == 'cancelled' && json['cancelled_by'] == null,
      itemCount: (json['item_count'] as num?)?.toInt() ?? 0,
      unitCount: (json['unit_count'] as num?)?.toInt() ?? 0,
      firstItem: json['first_item'] as String?,
      items: (json['items'] as List? ?? const []).map((i) => OrderItem.fromJson(i as Map<String, dynamic>)).toList(),
      history: (json['history'] as List? ?? const [])
          .map((h) => OrderHistoryEntry.fromJson(h as Map<String, dynamic>))
          .toList(),
      actions: OrderActions.fromJson(json['actions'] as Map<String, dynamic>?),
      createdAt: _time(json['created_at']),
      completedAt: _time(json['completed_at']),
    );
  }
}

/// Which orders a list shows.
enum OrderFilter {
  active('active', 'Active'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled');

  const OrderFilter(this.apiValue, this.label);

  final String apiValue;
  final String label;
}

class OrderList {
  const OrderList({this.orders = const [], this.newCount = 0, this.activeCount = 0});

  final List<ShopOrder> orders;

  /// Orders waiting for the shop to confirm.
  final int newCount;
  final int activeCount;
}

/// One product line in the checkout.
class CheckoutLine {
  const CheckoutLine(this.productId, this.quantity);

  final int productId;
  final int quantity;
}

/// What the customer sends to place an order with one shop.
class CheckoutInput {
  const CheckoutInput({
    required this.shopId,
    required this.lines,
    required this.fulfilment,
    required this.payMethod,
    required this.contactPhone,
    this.deliveryAddress,
    this.deliveryLocation,
    this.note,
  });

  final int shopId;
  final List<CheckoutLine> lines;
  final Fulfilment fulfilment;
  final OrderPayMethod payMethod;
  final String contactPhone;
  final String? deliveryAddress;
  final GeoPoint? deliveryLocation;
  final String? note;

  /// [requestId] lets the server spot the same checkout sent twice.
  Map<String, dynamic> toJson({String? requestId}) => {
    'client_request_id': ?requestId,
    'garage_id': shopId,
    'items': [for (final l in lines) {'product_id': l.productId, 'quantity': l.quantity}],
    'fulfilment': fulfilment.apiValue,
    'payment_method': payMethod == OrderPayMethod.online ? 'online' : 'cash',
    'contact_phone': contactPhone,
    if (fulfilment == Fulfilment.delivery) 'delivery_address': deliveryAddress,
    if (fulfilment == Fulfilment.delivery && deliveryLocation != null) ...{
      'delivery_latitude': deliveryLocation!.latitude,
      'delivery_longitude': deliveryLocation!.longitude,
    },
    if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
  };
}
