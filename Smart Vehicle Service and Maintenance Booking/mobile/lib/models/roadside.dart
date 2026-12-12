import 'package:flutter/material.dart';

import 'geo.dart';
import 'order.dart' show OnlinePayVia;

double? _optNum(Object? v) => v == null ? null : (v as num).toDouble();
DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

/// Whether a shop goes out to breakdowns, how far and its call-out fee.
class RoadsideTerms {
  const RoadsideTerms({this.offered = false, this.radiusKm = 10, this.fee = 0});

  const RoadsideTerms.none() : offered = false, radiusKm = 10, fee = 0;

  final bool offered;
  final double radiusKm;
  final double fee;

  factory RoadsideTerms.fromJson(Map<String, dynamic> json) => RoadsideTerms(
    offered: json['offers_roadside'] as bool? ?? false,
    radiusKm: _optNum(json['roadside_radius_km']) ?? 10,
    fee: _optNum(json['roadside_fee']) ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'offers_roadside': offered,
    'roadside_radius_km': radiusKm,
    'roadside_fee': fee,
  };
}

enum RoadsideProblem {
  flatTyre('flat_tyre', 'Flat tyre', Icons.tire_repair),
  battery('battery', 'Battery dead', Icons.battery_alert),
  wontStart('wont_start', "Won't start", Icons.car_repair),
  fuel('fuel', 'Out of fuel', Icons.local_gas_station),
  overheating('overheating', 'Overheating', Icons.thermostat),
  lockedOut('locked_out', 'Locked out', Icons.key_off),
  accident('accident', 'Accident / towing', Icons.car_crash),
  other('other', 'Other problem', Icons.help_outline);

  const RoadsideProblem(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static RoadsideProblem fromApi(String? v) => values.firstWhere((p) => p.apiValue == v, orElse: () => other);
}

enum RoadsideStatus {
  open('open', 'Finding a shop'),
  accepted('accepted', 'Shop accepted'),
  onTheWay('on_the_way', 'On the way'),
  arrived('arrived', 'Shop arrived'),
  completed('completed', 'Done'),
  cancelled('cancelled', 'Cancelled');

  const RoadsideStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  bool get isActive => this != completed && this != cancelled;

  static RoadsideStatus? fromApi(String? v) => values.where((s) => s.apiValue == v).firstOrNull;
}

/// A shop that can come to a location (before the request is sent).
class RoadsideHelper {
  const RoadsideHelper({required this.id, required this.name, required this.fee, required this.distanceKm, this.area, this.phone});

  final int id;
  final String name;
  final String? area;
  final String? phone;
  final double fee;
  final double distanceKm;

  factory RoadsideHelper.fromJson(Map<String, dynamic> json) => RoadsideHelper(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    area: json['area'] as String?,
    phone: json['business_phone'] as String?,
    fee: _optNum(json['fee']) ?? 0,
    distanceKm: _optNum(json['distance_km']) ?? 0,
  );
}

/// The shop that took the job.
class RoadsideShop {
  const RoadsideShop({required this.id, required this.name, this.area, this.phone, this.whatsApp, this.location, this.distanceKm});

  final int id;
  final String name;
  final String? area;
  final String? phone;
  final String? whatsApp;
  final GeoPoint? location;

  /// From the customer.
  final double? distanceKm;

  factory RoadsideShop.fromJson(Map<String, dynamic> json) {
    final lat = _optNum(json['latitude']);
    final lng = _optNum(json['longitude']);
    return RoadsideShop(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      area: json['area'] as String?,
      phone: json['business_phone'] as String?,
      whatsApp: json['whatsapp_number'] as String?,
      location: lat == null || lng == null ? null : GeoPoint(lat, lng),
      distanceKm: _optNum(json['distance_km']),
    );
  }
}

class RoadsidePayment {
  const RoadsidePayment({this.paid = false, this.cash = false, this.via, this.reference, this.paidAt});

  final bool paid;

  /// Paid in cash (else online through the sandbox).
  final bool cash;
  final OnlinePayVia? via;
  final String? reference;
  final DateTime? paidAt;

  String get methodLabel => cash ? 'Cash' : 'Online · ${via?.label ?? 'sandbox'} (sandbox)';

  factory RoadsidePayment.fromJson(Map<String, dynamic> json) => RoadsidePayment(
    paid: json['status'] == 'paid',
    cash: json['method'] == 'cash',
    via: OnlinePayVia.fromApi(json['paid_via'] as String?),
    reference: json['reference'] as String?,
    paidAt: _time(json['paid_at']),
  );
}

class RoadsideActions {
  const RoadsideActions({
    this.canCancel = false,
    this.canPay = false,
    this.canAccept = false,
    this.canDecline = false,
    this.nextStatus,
    this.canRelease = false,
    this.canMarkCash = false,
  });

  final bool canCancel;
  final bool canPay;
  final bool canAccept;
  final bool canDecline;
  final RoadsideStatus? nextStatus;
  final bool canRelease;
  final bool canMarkCash;

  factory RoadsideActions.fromJson(Map<String, dynamic>? j) => j == null
      ? const RoadsideActions()
      : RoadsideActions(
          canCancel: j['can_cancel'] as bool? ?? false,
          canPay: j['can_pay'] as bool? ?? false,
          canAccept: j['can_accept'] as bool? ?? false,
          canDecline: j['can_decline'] as bool? ?? false,
          nextStatus: RoadsideStatus.fromApi(j['next_status'] as String?),
          canRelease: j['can_release'] as bool? ?? false,
          canMarkCash: j['can_mark_cash'] as bool? ?? false,
        );
}

/// A shop owner's branch that can take an open request.
class RoadsideBranch {
  const RoadsideBranch({required this.id, required this.name, required this.distanceKm, required this.fee});

  final int id;
  final String name;
  final double distanceKm;
  final double fee;

  factory RoadsideBranch.fromJson(Map<String, dynamic> json) => RoadsideBranch(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    distanceKm: _optNum(json['distance_km']) ?? 0,
    fee: _optNum(json['fee']) ?? 0,
  );
}

class RoadsideUpdate {
  const RoadsideUpdate({this.note, this.by, this.at});

  final String? note;
  final String? by;
  final DateTime? at;

  factory RoadsideUpdate.fromJson(Map<String, dynamic> json) => RoadsideUpdate(
    note: json['note'] as String?,
    by: json['by'] as String?,
    at: _time(json['created_at']),
  );
}

/// A customer's call for help at the roadside.
class RoadsideRequest {
  const RoadsideRequest({
    required this.id,
    required this.code,
    required this.problem,
    required this.location,
    required this.status,
    required this.customerName,
    this.description,
    this.locationNote,
    this.contactPhone,
    this.vehicle,
    this.vehicleReg,
    this.shop,
    this.etaMinutes,
    this.calloutFee,
    this.finalAmount,
    this.workNote,
    this.payment = const RoadsidePayment(),
    this.cancelReason,
    this.expired = false,
    this.openSince,
    this.expiresAt,
    this.branches = const [],
    this.history = const [],
    this.actions = const RoadsideActions(),
    this.createdAt,
    this.acceptedAt,
    this.completedAt,
  });

  final int id;
  final String code;
  final RoadsideProblem problem;
  final String? description;
  final GeoPoint location;
  final String? locationNote;

  /// Null for a shop until it accepts.
  final String? contactPhone;

  /// "Toyota Corolla".
  final String? vehicle;
  final String? vehicleReg;
  final String customerName;
  final RoadsideStatus status;
  final RoadsideShop? shop;
  final int? etaMinutes;
  final double? calloutFee;
  final double? finalAmount;
  final String? workNote;
  final RoadsidePayment payment;
  final String? cancelReason;

  /// Closed because no shop accepted in time (not cancelled by the customer).
  final bool expired;

  /// While open: since when it has waited for a shop, and when it closes if none accepts.
  final DateTime? openSince;
  final DateTime? expiresAt;

  String get statusLabel => expired ? 'No shop accepted' : status.label;

  /// Open and waiting for [after] or longer.
  bool waitedLong({Duration after = const Duration(minutes: 10), DateTime? now}) =>
      status == RoadsideStatus.open && openSince != null && (now ?? DateTime.now()).difference(openSince!) >= after;

  /// Shop owner: their branches that can take this open request, nearest first.
  final List<RoadsideBranch> branches;
  final List<RoadsideUpdate> history;
  final RoadsideActions actions;
  final DateTime? createdAt;
  final DateTime? acceptedAt;
  final DateTime? completedAt;

  factory RoadsideRequest.fromJson(Map<String, dynamic> json) {
    final v = json['vehicle'] as Map<String, dynamic>?;
    return RoadsideRequest(
      id: (json['id'] as num).toInt(),
      code: json['request_code'] as String? ?? '',
      problem: RoadsideProblem.fromApi(json['problem'] as String?),
      description: json['description'] as String?,
      location: GeoPoint(_optNum(json['latitude']) ?? 0, _optNum(json['longitude']) ?? 0),
      locationNote: json['location_note'] as String?,
      contactPhone: json['contact_phone'] as String?,
      vehicle: v == null ? null : '${v['make']} ${v['model']}',
      vehicleReg: v?['registration_number'] as String?,
      customerName: (json['customer'] as Map<String, dynamic>?)?['name'] as String? ?? '',
      status: RoadsideStatus.fromApi(json['status'] as String?) ?? RoadsideStatus.open,
      shop: json['garage'] == null ? null : RoadsideShop.fromJson(json['garage'] as Map<String, dynamic>),
      etaMinutes: (json['eta_minutes'] as num?)?.toInt(),
      calloutFee: _optNum(json['callout_fee']),
      finalAmount: _optNum(json['final_amount']),
      workNote: json['work_note'] as String?,
      payment: RoadsidePayment.fromJson(json['payment'] as Map<String, dynamic>? ?? const {}),
      cancelReason: json['cancel_reason'] as String?,
      expired: json['expired'] as bool? ?? false,
      openSince: _time(json['open_since']),
      expiresAt: _time(json['expires_at']),
      branches: (json['branches'] as List? ?? const [])
          .map((b) => RoadsideBranch.fromJson(b as Map<String, dynamic>))
          .toList(),
      history: (json['history'] as List? ?? const [])
          .map((h) => RoadsideUpdate.fromJson(h as Map<String, dynamic>))
          .toList(),
      actions: RoadsideActions.fromJson(json['actions'] as Map<String, dynamic>?),
      createdAt: _time(json['created_at']),
      acceptedAt: _time(json['accepted_at']),
      completedAt: _time(json['completed_at']),
    );
  }
}

class RoadsideList {
  const RoadsideList({this.requests = const [], this.openCount = 0, this.activeCount = 0});

  final List<RoadsideRequest> requests;

  /// Shop owner: open requests near their branches.
  final int openCount;

  /// Requests in progress (customer) or jobs the shop is on.
  final int activeCount;
}

/// What a customer sends to ask for help.
class RoadsideInput {
  const RoadsideInput({
    required this.problem,
    required this.location,
    required this.contactPhone,
    this.description,
    this.locationNote,
    this.vehicleId,
  });

  final RoadsideProblem problem;
  final GeoPoint location;
  final String contactPhone;
  final String? description;
  final String? locationNote;
  final int? vehicleId;

  Map<String, dynamic> toJson() => {
    'problem': problem.apiValue,
    'latitude': location.latitude,
    'longitude': location.longitude,
    'contact_phone': contactPhone,
    if ((description ?? '').trim().isNotEmpty) 'description': description!.trim(),
    if ((locationNote ?? '').trim().isNotEmpty) 'location_note': locationNote!.trim(),
    'vehicle_id': ?vehicleId,
  };
}
