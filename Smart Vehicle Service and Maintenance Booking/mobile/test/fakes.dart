import 'package:smart_vehicle_service/models/admin.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/chat.dart';
import 'package:smart_vehicle_service/models/order.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/geo.dart';
import 'package:smart_vehicle_service/models/inventory.dart';
import 'package:smart_vehicle_service/models/invoice.dart';
import 'package:smart_vehicle_service/models/maintenance.dart';
import 'package:smart_vehicle_service/models/mechanic.dart';
import 'package:smart_vehicle_service/models/product.dart';
import 'package:smart_vehicle_service/models/quotation.dart';
import 'package:smart_vehicle_service/models/review.dart';
import 'package:smart_vehicle_service/services/admin_api.dart';
import 'package:smart_vehicle_service/services/booking_api.dart';
import 'package:smart_vehicle_service/services/chat_api.dart';
import 'package:smart_vehicle_service/services/order_api.dart';
import 'package:smart_vehicle_service/models/vehicle.dart';
import 'package:smart_vehicle_service/services/api_client.dart';
import 'package:smart_vehicle_service/services/garage_api.dart';
import 'package:smart_vehicle_service/services/inventory_api.dart';
import 'package:smart_vehicle_service/models/roadside.dart';
import 'package:smart_vehicle_service/models/service_request.dart';
import 'package:smart_vehicle_service/services/links.dart';
import 'package:smart_vehicle_service/services/location_service.dart';
import 'package:smart_vehicle_service/services/photo_picker.dart';
import 'package:smart_vehicle_service/services/product_api.dart';
import 'package:smart_vehicle_service/services/roadside_api.dart';
import 'package:smart_vehicle_service/services/vehicle_api.dart';

/// In-memory stand-in for /api/vehicles, with service history and reminders.
/// Urgency is worked out like the API: overdue, soon (14 days / 500 km), planned.
class FakeVehicleApi implements VehicleApi {
  final List<Vehicle> vehicles = [];
  int _nextId = 1;

  /// Raw stored data; read the API methods for what the app sees.
  final List<ServiceRecord> records = [];
  final Map<int, int> _recordVehicle = {};
  final List<StoredReminder> storedReminders = [];
  int _nextRecordId = 1;
  int _nextReminderId = 1;

  static DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  Vehicle _build(int id, VehicleInput i) => Vehicle(
        id: id,
        registrationNumber: i.registrationNumber.trim().toUpperCase(),
        make: i.make.trim(),
        model: i.model.trim(),
        type: i.type,
        modelYear: i.modelYear,
        mileageKm: i.mileageKm,
      );

  Vehicle _vehicle(int id) {
    final v = vehicles.firstWhere(
      (x) => x.id == id,
      orElse: () => throw const ApiException('Vehicle not found.', statusCode: 404),
    );
    final history = _history(id);
    final active = _reminders(v).active;
    return Vehicle(
      id: v.id,
      registrationNumber: v.registrationNumber,
      make: v.make,
      model: v.model,
      type: v.type,
      modelYear: v.modelYear,
      mileageKm: v.mileageKm,
      lastServiceDate: history.isEmpty ? null : history.first.serviceDate,
      nextReminder: active.isEmpty ? null : active.first,
      dueReminders: active.where((r) => r.urgency != ReminderUrgency.planned).length,
    );
  }

  void _setMileage(int id, int km) {
    final i = vehicles.indexWhere((x) => x.id == id);
    final v = vehicles[i];
    if (v.mileageKm != null && v.mileageKm! >= km) return;
    vehicles[i] = Vehicle(
      id: v.id,
      registrationNumber: v.registrationNumber,
      make: v.make,
      model: v.model,
      type: v.type,
      modelYear: v.modelYear,
      mileageKm: km,
    );
  }

  void _checkDuplicate(VehicleInput i, {int? exceptId}) {
    final reg = i.registrationNumber.trim().toUpperCase();
    if (vehicles.any((v) => v.registrationNumber == reg && v.id != exceptId)) {
      throw const ApiException(
        'This vehicle is already registered.',
        statusCode: 409,
        fieldErrors: {'registration_number': 'This registration number is already registered.'},
      );
    }
  }

  @override
  Future<List<Vehicle>> list() async => [for (final v in vehicles.reversed) _vehicle(v.id)];

  @override
  Future<Vehicle> create(VehicleInput input) async {
    _checkDuplicate(input);
    final v = _build(_nextId++, input);
    vehicles.add(v);
    return _vehicle(v.id);
  }

  @override
  Future<Vehicle> update(int id, VehicleInput input) async {
    _checkDuplicate(input, exceptId: id);
    final v = _build(id, input);
    vehicles[vehicles.indexWhere((x) => x.id == id)] = v;
    return _vehicle(id);
  }

  @override
  Future<void> delete(int id) async {
    vehicles.removeWhere((v) => v.id == id);
    storedReminders.removeWhere((r) => r.vehicleId == id);
  }

  @override
  Future<Vehicle> updateMileage(int vehicleId, int km) async {
    final v = _vehicle(vehicleId);
    if (v.mileageKm != null && km < v.mileageKm!) {
      throw ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'mileage_km': 'It was ${v.mileageKm} km.'});
    }
    _setMileage(vehicleId, km);
    return _vehicle(vehicleId);
  }

  // --- History -----------------------------------------------------------------

  List<ServiceRecord> _history(int vehicleId) =>
      records.where((r) => _recordVehicle[r.id] == vehicleId).toList()
        ..sort((a, b) => b.serviceDate.compareTo(a.serviceDate) != 0
            ? b.serviceDate.compareTo(a.serviceDate)
            : b.id.compareTo(a.id));

  /// Adds an entry as if a booking had been delivered.
  ServiceRecord addBookingRecord(int vehicleId, ServiceRecord record) {
    final r = ServiceRecord(
      id: _nextRecordId++,
      title: record.title,
      serviceDate: record.serviceDate,
      fromBooking: true,
      notes: record.notes,
      odometerKm: record.odometerKm,
      cost: record.cost,
      garageName: record.garageName,
      warrantyUntil: record.warrantyUntil,
      underWarranty: record.warrantyUntil != null && !record.warrantyUntil!.isBefore(_today),
      bookingId: record.bookingId,
      bookingCode: record.bookingCode,
    );
    records.add(r);
    _recordVehicle[r.id] = vehicleId;
    return r;
  }

  ServiceRecord _fromInput(int id, ServiceRecordInput i) {
    if (i.title.trim().length < 2) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'title': 'Say what was done, e.g. Oil change.'});
    }
    if (i.serviceDate.isAfter(_today)) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'service_date': 'The service date cannot be in the future.'});
    }
    return ServiceRecord(
      id: id,
      title: i.title.trim(),
      serviceDate: i.serviceDate,
      notes: i.notes.trim().isEmpty ? null : i.notes.trim(),
      odometerKm: i.odometerKm,
      cost: i.cost,
      garageName: i.garageName.trim().isEmpty ? null : i.garageName.trim(),
      warrantyUntil: i.warrantyUntil,
      underWarranty: i.warrantyUntil != null && !i.warrantyUntil!.isBefore(_today),
    );
  }

  ServiceRecord _editable(int vehicleId, int recordId) {
    final r = records.firstWhere(
      (x) => x.id == recordId && _recordVehicle[x.id] == vehicleId,
      orElse: () => throw const ApiException('History entry not found.', statusCode: 404),
    );
    if (r.fromBooking) {
      throw const ApiException('Services booked through the app cannot be changed.', statusCode: 409);
    }
    return r;
  }

  @override
  Future<List<ServiceRecord>> history(int vehicleId) async {
    _vehicle(vehicleId);
    return _history(vehicleId);
  }

  @override
  Future<(ServiceRecord, Vehicle)> addRecord(int vehicleId, ServiceRecordInput input) async {
    _vehicle(vehicleId);
    final r = _fromInput(_nextRecordId++, input);
    records.add(r);
    _recordVehicle[r.id] = vehicleId;
    if (r.odometerKm != null) _setMileage(vehicleId, r.odometerKm!);
    return (r, _vehicle(vehicleId));
  }

  @override
  Future<(ServiceRecord, Vehicle)> updateRecord(int vehicleId, int recordId, ServiceRecordInput input) async {
    final old = _editable(vehicleId, recordId);
    final r = _fromInput(old.id, input);
    records[records.indexOf(old)] = r;
    if (r.odometerKm != null) _setMileage(vehicleId, r.odometerKm!);
    return (r, _vehicle(vehicleId));
  }

  @override
  Future<void> deleteRecord(int vehicleId, int recordId) async => records.remove(_editable(vehicleId, recordId));

  // --- Reminders ---------------------------------------------------------------

  Reminder _view(StoredReminder s, Vehicle v) {
    final days = s.completed || s.dueDate == null ? null : s.dueDate!.difference(_today).inDays;
    final km = s.completed || s.dueKm == null || v.mileageKm == null ? null : s.dueKm! - v.mileageKm!;
    ReminderUrgency? urgency;
    if (!s.completed) {
      urgency = (days != null && days < 0) || (km != null && km <= 0)
          ? ReminderUrgency.overdue
          : (days != null && days <= 14) || (km != null && km <= 500)
              ? ReminderUrgency.soon
              : ReminderUrgency.planned;
    }
    return Reminder(
      id: s.id,
      vehicleId: s.vehicleId,
      title: s.title,
      notes: s.notes,
      dueDate: s.dueDate,
      dueKm: s.dueKm,
      repeatMonths: s.repeatMonths,
      repeatKm: s.repeatKm,
      completed: s.completed,
      daysLeft: days,
      kmLeft: km,
      urgency: urgency,
      completedAt: s.completedAt,
      completedKm: s.completedKm,
    );
  }

  ReminderList _reminders(Vehicle v) {
    final mine = storedReminders.where((r) => r.vehicleId == v.id).map((s) => _view(s, v)).toList();
    int rank(Reminder r) => ReminderUrgency.values.indexOf(r.urgency!);
    final active = mine.where((r) => !r.completed).toList()
      ..sort((a, b) {
        final c = rank(a).compareTo(rank(b));
        if (c != 0) return c;
        return (a.daysLeft ?? 1 << 30).compareTo(b.daysLeft ?? 1 << 30);
      });
    final done = mine.where((r) => r.completed).toList()..sort((a, b) => b.id.compareTo(a.id));
    return ReminderList(active: active, completed: done);
  }

  StoredReminder _validate(Vehicle v, int id, ReminderInput i) {
    final errors = <String, String>{};
    if (i.title.trim().length < 2) errors['title'] = 'Say what is due, e.g. Oil change.';
    if (i.dueDate == null && i.dueKm == null) errors['due_date'] = 'Set a date, a mileage, or both.';
    if (i.dueDate != null && i.dueDate!.isBefore(_today)) errors['due_date'] = 'Choose today or a later date.';
    if (i.dueKm != null && v.mileageKm != null && i.dueKm! <= v.mileageKm!) {
      errors['due_odometer_km'] = 'The vehicle is already at ${v.mileageKm} km.';
    }
    if (i.repeatMonths != null && i.dueDate == null) errors['repeat_months'] = 'Set a due date to repeat by months.';
    if (i.repeatKm != null && i.dueKm == null) errors['repeat_km'] = 'Set a due mileage to repeat by km.';
    if (errors.isNotEmpty) {
      throw ApiException('Please fix the highlighted fields.', statusCode: 400, fieldErrors: errors);
    }
    return StoredReminder(
      id: id,
      vehicleId: v.id,
      title: i.title.trim(),
      notes: i.notes.trim().isEmpty ? null : i.notes.trim(),
      dueDate: i.dueDate,
      dueKm: i.dueKm,
      repeatMonths: i.repeatMonths,
      repeatKm: i.repeatKm,
    );
  }

  StoredReminder _stored(int vehicleId, int reminderId) => storedReminders.firstWhere(
        (r) => r.id == reminderId && r.vehicleId == vehicleId,
        orElse: () => throw const ApiException('Reminder not found.', statusCode: 404),
      );

  @override
  Future<ReminderList> reminders(int vehicleId) async => _reminders(_vehicle(vehicleId));

  @override
  Future<Reminder> addReminder(int vehicleId, ReminderInput input) async {
    final v = _vehicle(vehicleId);
    final s = _validate(v, _nextReminderId++, input);
    storedReminders.add(s);
    return _view(s, v);
  }

  @override
  Future<Reminder> updateReminder(int vehicleId, int reminderId, ReminderInput input) async {
    final old = _stored(vehicleId, reminderId);
    if (old.completed) throw const ApiException('This reminder is already done.', statusCode: 409);
    final v = _vehicle(vehicleId);
    final s = _validate(v, old.id, input);
    storedReminders[storedReminders.indexOf(old)] = s;
    return _view(s, v);
  }

  @override
  Future<void> deleteReminder(int vehicleId, int reminderId) async =>
      storedReminders.remove(_stored(vehicleId, reminderId));

  @override
  Future<ReminderDone> completeReminder(int vehicleId, int reminderId,
      {int? odometerKm, bool addToHistory = false}) async {
    final s = _stored(vehicleId, reminderId);
    if (s.completed) throw const ApiException('This reminder is already done.', statusCode: 409);
    final before = _vehicle(vehicleId);
    if (odometerKm != null && before.mileageKm != null && odometerKm < before.mileageKm!) {
      throw ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'odometer_km': 'The vehicle is already at ${before.mileageKm} km.'});
    }
    if (odometerKm != null) _setMileage(vehicleId, odometerKm);
    final reading = odometerKm ?? before.mileageKm;
    s
      ..completed = true
      ..completedAt = DateTime.now()
      ..completedKm = reading;
    StoredReminder? next;
    if (s.repeatMonths != null || s.repeatKm != null) {
      final t = _today;
      next = StoredReminder(
        id: _nextReminderId++,
        vehicleId: vehicleId,
        title: s.title,
        notes: s.notes,
        dueDate: s.repeatMonths == null ? null : DateTime(t.year, t.month + s.repeatMonths!, t.day),
        dueKm: s.repeatKm == null ? null : (reading ?? s.dueKm!) + s.repeatKm!,
        repeatMonths: s.repeatMonths,
        repeatKm: s.repeatKm,
      );
      storedReminders.add(next);
    }
    if (addToHistory) {
      final r = ServiceRecord(id: _nextRecordId++, title: s.title, serviceDate: _today, notes: s.notes, odometerKm: reading);
      records.add(r);
      _recordVehicle[r.id] = vehicleId;
    }
    final v = _vehicle(vehicleId);
    return ReminderDone(reminder: _view(s, v), next: next == null ? null : _view(next, v), vehicle: v);
  }
}

class StoredReminder {
  StoredReminder({
    required this.id,
    required this.vehicleId,
    required this.title,
    this.notes,
    this.dueDate,
    this.dueKm,
    this.repeatMonths,
    this.repeatKm,
  });

  final int id;
  final int vehicleId;
  final String title;
  final String? notes;
  DateTime? dueDate;
  final int? dueKm;
  final int? repeatMonths;
  final int? repeatKm;
  bool completed = false;
  DateTime? completedAt;
  int? completedKm;
}

/// In-memory stand-in for /api/garages and /api/services.
class FakeGarageApi implements GarageApi {
  FakeGarageApi({this.mine, List<Garage>? others, List<Review>? reviews})
      : others = others ?? [],
        reviewList = reviews ?? [];

  Garage? mine;
  final List<Garage> others;

  /// Every garage's reviews, newest first (the fake serves the same list for any garage).
  final List<Review> reviewList;

  static const catalogue = [
    ServiceCategory(id: 1, name: 'Oil & filter change'),
    ServiceCategory(id: 2, name: 'Brake service'),
    ServiceCategory(id: 3, name: 'Car wash'),
  ];

  @override
  Future<List<ServiceCategory>> serviceCatalogue() async => catalogue;

  @override
  Future<Garage?> myGarage() async => mine;

  /// Every branch the owner runs; [mine] is the one being worked on.
  late final List<Garage> branchList = [?mine];

  /// The id passed to the last [useBranch] call.
  int? activeBranch;
  int _nextBranchId = 200;

  Garage _fromInput(GarageProfileInput i, {required int id, required GarageStatus status, List<OfferedService> services = const []}) =>
      Garage(
        id: id,
        name: i.name.trim(),
        businessPhone: i.businessPhone.trim(),
        whatsappNumber: (i.whatsappNumber ?? '').trim().isEmpty ? null : i.whatsappNumber!.trim(),
        address: i.address.trim(),
        area: (i.area ?? '').trim().isEmpty ? null : i.area!.trim(),
        status: status,
        services: services,
        location: i.location,
      );

  void _replaceMine(Garage g) {
    final at = branchList.indexWhere((b) => b.id == g.id);
    at < 0 ? branchList.add(g) : branchList[at] = g;
    mine = g;
  }

  @override
  Future<List<Garage>> branches() async => List.of(branchList);

  @override
  Future<Garage> openBranch(GarageProfileInput i) async {
    if (i.location == null) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'location': 'Set the branch location on the map.'});
    }
    final g = _fromInput(i, id: _nextBranchId++, status: GarageStatus.pending);
    branchList.add(g);
    return g;
  }

  @override
  void useBranch(int? garageId) {
    activeBranch = garageId;
    final found = branchList.where((b) => b.id == garageId);
    if (found.isNotEmpty) mine = found.first;
  }

  @override
  Future<Garage> saveMyGarage(GarageProfileInput i) async {
    final g = _fromInput(i, id: mine?.id ?? 99, status: GarageStatus.pending, services: mine?.services ?? const []);
    _replaceMine(g);
    return g;
  }

  DeliveryTerms? savedDelivery;

  @override
  Future<Garage> saveRoadside(RoadsideTerms terms) async {
    savedRoadside = terms;
    final g = mine!;
    if (terms.offered && g.location == null) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'offers_roadside': 'Set your shop location on the map first (Edit profile).'});
    }
    final updated = Garage(
      id: g.id, name: g.name, businessPhone: g.businessPhone, address: g.address, area: g.area, status: g.status,
      services: g.services, location: g.location, delivery: g.delivery, roadside: terms,
    );
    _replaceMine(updated);
    return updated;
  }

  RoadsideTerms? savedRoadside;

  /// New services this branch asked for, newest first.
  final List<ServiceRequest> serviceRequestList = [];

  @override
  Future<List<ServiceRequest>> myServiceRequests() async => [...serviceRequestList];

  @override
  Future<ServiceRequest> requestService(ServiceRequestInput input) async {
    final name = input.name.trim();
    if (catalogue.any((c) => c.name.toLowerCase() == name.toLowerCase())) {
      final msg = '"$name" is already in the list. Tick it under Services & prices.';
      throw ApiException(msg, statusCode: 409, fieldErrors: {'name': msg});
    }
    final r = FakeAdminApi.sampleRequest(900 + serviceRequestList.length, name,
        price: input.startingPrice, minutes: input.estimatedMinutes, garage: mine?.name ?? 'My garage', description: input.description);
    serviceRequestList.insert(0, r);
    return r;
  }

  @override
  Future<ServiceRequest> withdrawServiceRequest(int id) async {
    final i = serviceRequestList.indexWhere((r) => r.id == id);
    final r = serviceRequestList[i];
    final done = FakeAdminApi.sampleRequest(r.id, r.name,
        price: r.startingPrice, minutes: r.estimatedMinutes, garage: r.garageName, status: ServiceRequestStatus.withdrawn);
    serviceRequestList[i] = done;
    return done;
  }

  @override
  Future<Garage> saveDelivery(DeliveryTerms terms) async {
    savedDelivery = terms;
    final g = mine!;
    final updated = Garage(
      id: g.id, name: g.name, businessPhone: g.businessPhone, address: g.address, area: g.area, status: g.status,
      services: g.services, location: g.location, delivery: terms, roadside: g.roadside,
    );
    _replaceMine(updated);
    return updated;
  }

  @override
  Future<Garage> saveMyServices(List<OfferedService> services) async {
    final g = mine!;
    final updated = Garage(
      id: g.id,
      name: g.name,
      businessPhone: g.businessPhone,
      address: g.address,
      area: g.area,
      status: g.status,
      services: services,
      location: g.location,
    );
    _replaceMine(updated);
    return updated;
  }

  @override
  Future<List<Garage>> search({String query = '', int? serviceId, GeoPoint? near, double? maxKm, bool byRating = false}) async {
    final q = query.trim().toLowerCase();
    final found = others
        .where((g) => q.isEmpty || g.name.toLowerCase().contains(q) || (g.area ?? '').toLowerCase().contains(q))
        .where((g) => serviceId == null || g.services.any((s) => s.serviceId == serviceId))
        .map((g) => near == null || g.location == null ? g : g.withDistance(near.distanceTo(g.location!)))
        .where((g) => near == null || maxKm == null || (g.distanceKm != null && g.distanceKm! <= maxKm))
        .toList();
    if (near != null && !byRating) {
      found.sort((a, b) => (a.distanceKm ?? double.infinity).compareTo(b.distanceKm ?? double.infinity));
    }
    return found;
  }

  @override
  Future<Garage> details(int id, {GeoPoint? near}) async {
    final g = others.firstWhere((g) => g.id == id);
    return near == null || g.location == null ? g : g.withDistance(near.distanceTo(g.location!));
  }

  @override
  Future<ReviewPage> reviews(int garageId, {int offset = 0, int limit = 20, int? stars}) async {
    final counts = <int, int>{for (var s = 1; s <= 5; s++) s: reviewList.where((r) => r.rating == s).length};
    final total = reviewList.length;
    final sum = reviewList.fold<int>(0, (a, r) => a + r.rating);
    final matching = reviewList.where((r) => stars == null || r.rating == stars).toList();
    return ReviewPage(
      summary: ReviewSummary(average: total == 0 ? 0 : sum / total, count: total, breakdown: counts),
      reviews: matching.skip(offset).take(limit).toList(),
      hasMore: matching.length > offset + limit,
    );
  }

  /// A review as the API would list it.
  static Review review({
    int id = 1,
    int rating = 5,
    String? comment,
    String customerName = 'Nadia R.',
    String? reply,
    int? bookingId,
    DateTime? createdAt,
  }) => Review(
    id: id,
    rating: rating,
    comment: comment,
    customerName: customerName,
    serviceName: 'Brake service',
    vehicle: 'Toyota Corolla',
    createdAt: createdAt ?? DateTime(2026, 12, 1, 10),
    reply: reply,
    repliedAt: reply == null ? null : DateTime(2026, 12, 2, 10),
    bookingId: bookingId,
  );

  /// The garage's staff. Rafiq has one open job.
  List<Mechanic> staff = [
    const Mechanic(id: 7, fullName: 'Rafiq Hasan', email: 'rafiq@example.com', phone: '01611111111',
        specialty: 'Brakes & suspension', activeJobs: 1, completedJobs: 4),
    const Mechanic(id: 8, fullName: 'Sumi Akter', email: 'sumi@example.com', phone: '01622222222'),
  ];
  int _nextMechanicId = 20;

  @override
  Future<List<Mechanic>> mechanics() async => List.of(staff);

  @override
  Future<Mechanic> addMechanic(MechanicInput input) async {
    if (staff.any((m) => m.phone == input.phone.trim())) {
      throw const ApiException('That email or phone is already used by another account.',
          statusCode: 409, fieldErrors: {'phone': 'An account with this phone number already exists.'});
    }
    final m = Mechanic(
      id: _nextMechanicId++,
      fullName: input.fullName.trim(),
      email: input.email.trim().toLowerCase(),
      phone: input.phone.trim(),
      specialty: (input.specialty ?? '').trim().isEmpty ? null : input.specialty!.trim(),
    );
    staff.add(m);
    return m;
  }

  @override
  Future<Mechanic> updateMechanic(int id, {bool? isActive, String? specialty}) async {
    final i = staff.indexWhere((m) => m.id == id);
    final m = staff[i];
    if (isActive == false && m.activeJobs > 0) {
      throw ApiException('Reassign their ${m.activeJobs} open job${m.activeJobs == 1 ? '' : 's'} first.',
          statusCode: 409);
    }
    return staff[i] = Mechanic(
      id: m.id,
      fullName: m.fullName,
      email: m.email,
      phone: m.phone,
      specialty: specialty ?? m.specialty,
      isActive: isActive ?? m.isActive,
      activeJobs: m.activeJobs,
      completedJobs: m.completedJobs,
    );
  }
}

/// In-memory stand-in for /api/bookings. [role] decides which status
/// changes are allowed, like the real API.
class FakeBookingApi implements BookingApi {
  FakeBookingApi({
    this.role = 'customer',
    this.garages = const [],
    FakeVehicleApi? vehicles,
    List<Booking>? bookings,
    this.garageApi,
    this.inventory,
  }) : vehicles = vehicles ?? FakeVehicleApi(),
       bookings = bookings ?? [];

  /// When set, replies to reviews also show up in its review list (by booking id).
  final FakeGarageApi? garageApi;

  /// Stock that parts used on jobs come from.
  final FakeInventoryApi? inventory;

  final String role;
  final List<Garage> garages;
  final FakeVehicleApi vehicles;
  final List<Booking> bookings;
  int _nextId = 100;

  /// 09:00 free, 09:30 full, 10:00 free.
  List<TimeSlot> slots = const [
    TimeSlot(time: '09:00', available: true),
    TimeSlot(time: '09:30', available: false, reason: 'full'),
    TimeSlot(time: '10:00', available: true),
  ];

  static const _transitions = {
    'customer': {
      BookingStatus.pending: [BookingStatus.cancelled],
      BookingStatus.confirmed: [BookingStatus.cancelled],
    },
    'garage_owner': {
      BookingStatus.pending: [BookingStatus.confirmed, BookingStatus.rejected],
      BookingStatus.confirmed: [BookingStatus.inspection, BookingStatus.inProgress, BookingStatus.cancelled],
      BookingStatus.inspection: [BookingStatus.cancelled],
      BookingStatus.quotationPending: [BookingStatus.cancelled],
      BookingStatus.approved: [BookingStatus.inProgress, BookingStatus.cancelled],
      BookingStatus.inProgress: [BookingStatus.completed],
      BookingStatus.completed: [BookingStatus.readyForPickup, BookingStatus.delivered],
      BookingStatus.readyForPickup: [BookingStatus.delivered],
    },
    // Only once the mechanic has accepted the job.
    'mechanic': {
      BookingStatus.confirmed: [BookingStatus.inspection],
      BookingStatus.approved: [BookingStatus.inProgress],
      BookingStatus.inProgress: [BookingStatus.completed],
    },
  };

  static const _assignable = [
    BookingStatus.confirmed,
    BookingStatus.inspection,
    BookingStatus.quotationPending,
    BookingStatus.approved,
    BookingStatus.inProgress,
  ];
  static const _updatable = [BookingStatus.approved, BookingStatus.inProgress, BookingStatus.quotationPending];

  /// Names of the garage's mechanics, by user id (matches [FakeGarageApi.staff]).
  static const mechanicNames = {7: 'Rafiq Hasan', 8: 'Sumi Akter'};

  static const _quotable = [
    BookingStatus.inspection,
    BookingStatus.quotationPending,
    BookingStatus.approved,
    BookingStatus.inProgress,
  ];

  /// Where an extra-work quotation goes back to if declined (quotation id -> status).
  final Map<int, BookingStatus?> _resume = {};
  int _nextQuoteId = 500;

  /// Last quotation the garage sent, as the app built it.
  QuotationDraft? lastDraft;

  /// A quotation with totals worked out like the API does.
  static Quotation quotation({
    int id = 1,
    int version = 1,
    QuotationStatus status = QuotationStatus.sent,
    List<QuotationItem>? items,
    double taxPercent = 0,
    String? garageNote,
    String? customerNote,
  }) {
    final lines =
        items ??
        const [
          QuotationItem(type: QuoteItemType.part, description: 'Front brake pads', quantity: 1, unitPrice: 4200),
          QuotationItem(type: QuoteItemType.labor, description: 'Brake service labour', quantity: 2, unitPrice: 400),
        ];
    double sum(QuoteItemType t) => lines.where((i) => i.type == t).fold(0.0, (a, i) => a + i.lineTotal);
    final subtotal = lines.fold(0.0, (a, i) => a + i.lineTotal);
    final tax = (subtotal * taxPercent).roundToDouble() / 100;
    return Quotation(
      id: id,
      version: version,
      status: status,
      items: lines,
      laborTotal: sum(QuoteItemType.labor),
      partsTotal: sum(QuoteItemType.part),
      otherCharges: sum(QuoteItemType.fee),
      subtotal: subtotal,
      taxPercent: taxPercent,
      taxAmount: tax,
      grandTotal: subtotal + tax,
      estimatedMinutes: 90,
      validUntil: DateTime.now().add(const Duration(days: 7)),
      garageNote: garageNote,
      customerNote: customerNote,
      sentAt: DateTime(2026, 12, 1, 11),
    );
  }

  static const sampleInspection = Inspection(
    summary: 'Front pads are worn and squeal when braking.',
    odometerKm: 52340,
    inspectedBy: 'Demo Garage Owner',
    findings: [
      InspectionFinding(
        itemName: 'Brakes',
        condition: FindingCondition.urgent,
        notes: 'Pads below 2 mm',
        recommendedAction: 'Replace front pads',
      ),
      InspectionFinding(itemName: 'Tyres', condition: FindingCondition.good),
    ],
  );

  static Booking sample({
    int id = 1,
    BookingStatus status = BookingStatus.pending,
    List<BookingStatus> next = const [],
    DateTime? start,
    Inspection? inspection,
    List<Quotation> quotations = const [],
    String role = 'customer',
    BookingMechanic? mechanic,
    List<RepairUpdate> repairUpdates = const [],
    int? progressPercent,
    Invoice? invoice,
    Review? review,
    List<PartUsage> partsUsed = const [],
  }) {
    final s = start ?? DateTime.now().add(const Duration(days: 2));
    final b = Booking(
      id: id,
      code: 'SVS-2026-00000$id',
      status: status,
      start: s,
      end: s.add(const Duration(minutes: 45)),
      serviceName: 'Oil & filter change',
      startingPrice: 2500,
      garageId: 1,
      garageName: 'Greenline Auto Care',
      garageArea: 'Dhanmondi',
      vehicleName: 'Toyota Corolla',
      vehicleRegistration: 'GA-1234',
      vehicleType: VehicleType.sedan,
      vehicleId: 1,
      customerName: 'Alex Morgan',
      customerPhone: '01712345678',
      nextStatuses: next,
      history: [BookingHistoryEntry(newStatus: BookingStatus.pending, changedAt: DateTime(2026, 12, 1, 9))],
    );
    return _rebuild(b, role, status, b.history, inspection, quotations,
        next: next,
        mechanic: mechanic,
        repairUpdates: repairUpdates,
        progressPercent: progressPercent,
        invoice: invoice,
        review: review,
        partsUsed: partsUsed);
  }

  static const _keep = Object();

  /// An invoice with totals worked out like the API does.
  static Invoice invoiceFor(
    InvoiceInput input, {
    int id = 1,
    double paid = 0,
    List<Payment> payments = const [],
  }) => Invoice(
    id: id,
    number: 'INV-2026-${id.toString().padLeft(5, '0')}',
    status: paid <= 0
        ? InvoiceStatus.issued
        : paid >= input.total
        ? InvoiceStatus.paid
        : InvoiceStatus.partiallyPaid,
    items: input.items,
    subtotal: input.subtotal,
    discount: input.appliedDiscount,
    taxPercent: input.taxPercent,
    taxAmount: input.taxAmount,
    total: input.total,
    amountPaid: paid,
    notes: input.notes,
    warrantyMonths: input.warrantyMonths == 0 ? null : input.warrantyMonths,
    issuedAt: DateTime(2026, 12, 3, 15),
    dueAt: DateTime(2026, 12, 3 + input.dueDays, 15),
    paidAt: paid >= input.total ? DateTime(2026, 12, 3, 16) : null,
    payments: payments,
  );

  /// The brake job from the design: pads ৳4,200 + labour ৳800 + 5% VAT = ৳5,250.
  static const brakeJob = InvoiceInput(
    items: [
      QuotationItem(type: QuoteItemType.part, description: 'Front brake pads', quantity: 1, unitPrice: 4200),
      QuotationItem(type: QuoteItemType.labor, description: 'Service charge', quantity: 1, unitPrice: 800),
    ],
    taxPercent: 5,
  );

  static const _invoicable = [BookingStatus.completed, BookingStatus.readyForPickup];

  /// Last invoice the garage issued, as the app built it.
  InvoiceInput? lastInvoiceInput;

  Booking _with(
    Booking b,
    BookingStatus status,
    List<BookingHistoryEntry> history, {
    Inspection? inspection,
    List<Quotation>? quotations,
    Object? mechanic = _keep,
    List<RepairUpdate>? repairUpdates,
    Object? invoice = _keep,
    Object? review = _keep,
    List<PartUsage>? partsUsed,
  }) {
    final updates = repairUpdates ?? b.repairUpdates;
    final withPercent = updates.where((u) => u.progressPercent != null);
    return _rebuild(b, role, status, history, inspection ?? b.inspection, quotations ?? b.quotations,
        mechanic: identical(mechanic, _keep) ? b.mechanic : mechanic as BookingMechanic?,
        repairUpdates: updates,
        progressPercent: withPercent.isEmpty ? null : withPercent.first.progressPercent,
        invoice: identical(invoice, _keep) ? b.invoice : invoice as Invoice?,
        review: identical(review, _keep) ? b.review : review as Review?,
        partsUsed: partsUsed ?? b.partsUsed);
  }

  /// Copies [b] with a new status, history, report and quotations, and works
  /// out the flags the API would send for [role].
  static Booking _rebuild(
    Booking b,
    String role,
    BookingStatus status,
    List<BookingHistoryEntry> history,
    Inspection? inspection,
    List<Quotation> quotations, {
    List<BookingStatus>? next,
    BookingMechanic? mechanic,
    List<RepairUpdate> repairUpdates = const [],
    int? progressPercent,
    Invoice? invoice,
    Review? review,
    List<PartUsage>? partsUsed,
  }) {
    final owner = role == 'garage_owner';
    final customer = role == 'customer';
    final open = invoice != null && invoice.status.isOpen;
    final approved = quotations.where((q) => q.status == QuotationStatus.approved);
    final canCreateInvoice = owner && invoice == null && _invoicable.contains(status);
    final working = role == 'mechanic' && mechanic?.status == AssignmentStatus.accepted;
    final mechanicRole = role == 'mechanic';
    final latest = quotations.isEmpty ? null : quotations.first;
    final priced = quotations.where((q) => q.status == QuotationStatus.sent || q.status == QuotationStatus.approved);
    return Booking(
      id: b.id,
      code: b.code,
      status: status,
      start: b.start,
      end: b.end,
      serviceName: b.serviceName,
      startingPrice: b.startingPrice,
      garageId: b.garageId,
      garageName: b.garageName,
      garageArea: b.garageArea,
      vehicleName: b.vehicleName,
      vehicleRegistration: b.vehicleRegistration,
      vehicleType: b.vehicleType,
      vehicleId: b.vehicleId,
      customerName: b.customerName,
      customerPhone: mechanicRole ? null : b.customerPhone, // the API hides it from mechanics
      issueDescription: b.issueDescription,
      nextStatuses: next ??
          (mechanicRole && !working ? const <BookingStatus>[] : _transitions[role]![status] ?? const <BookingStatus>[])
              .where((s) => s != BookingStatus.delivered || invoice?.status == InvoiceStatus.paid)
              .toList(),
      history: history,
      inspection: inspection,
      quotations: quotations,
      quotationTotal: priced.isEmpty ? null : priced.first.grandTotal,
      canEditInspection: (owner || working) && status == BookingStatus.inspection,
      canSendQuotation: owner && inspection != null && _quotable.contains(status),
      respondableQuotationId:
          role == 'customer' && status == BookingStatus.quotationPending && latest?.status == QuotationStatus.sent
          ? latest!.id
          : null,
      mechanic: mechanic,
      repairUpdates: repairUpdates,
      progressPercent: progressPercent,
      canAssignMechanic: owner && _assignable.contains(status),
      canRespondAssignment: mechanicRole && mechanic?.status == AssignmentStatus.assigned && _assignable.contains(status),
      canPostUpdate: (owner || working) && _updatable.contains(status),
      invoice: mechanicRole ? null : invoice,
      invoiceStatus: mechanicRole ? null : invoice?.status,
      invoiceTotal: mechanicRole ? null : invoice?.total,
      invoiceBalance: mechanicRole ? null : invoice?.balance,
      invoiceDraft: !canCreateInvoice
          ? null
          : approved.isEmpty
          ? InvoiceDraft(items: [
              QuotationItem(type: QuoteItemType.labor, description: b.serviceName, quantity: 1, unitPrice: b.startingPrice),
            ])
          : InvoiceDraft(items: approved.first.items, taxPercent: approved.first.taxPercent, fromQuotation: true),
      canCreateInvoice: canCreateInvoice,
      canVoidInvoice: owner && open && invoice.amountPaid == 0,
      canRecordPayment: owner && open,
      canPayOnline: customer && open,
      review: review,
      reviewRating: review?.rating,
      canReview: customer && status == BookingStatus.delivered && review == null,
      canEditReview:
          customer && review != null && DateTime.now().difference(review.createdAt) < const Duration(days: 30),
      canReplyReview: owner && review != null,
      partsUsed: owner || working ? (partsUsed ?? const []) : null,
      canUseParts: (owner || working) && _partsUsable.contains(status),
      canReturnParts: (owner || working) && (_partsUsable.contains(status) || status == BookingStatus.cancelled),
    );
  }

  static const _partsUsable = [
    BookingStatus.approved,
    BookingStatus.inProgress,
    BookingStatus.completed,
    BookingStatus.readyForPickup,
  ];

  @override
  Future<Booking> useParts(int bookingId, int partId, double quantity, {String? note}) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    if (!b.canUseParts) throw const ApiException('Parts can be recorded once the quotation is approved.', statusCode: 409);
    final part = inventory!.takeForJob(partId, quantity, b.code);
    return _replace(bookingId, (b) => _with(b, b.status, b.history, partsUsed: _addUsage(b.partsUsed!, part, quantity)));
  }

  @override
  Future<Booking> returnParts(int bookingId, int partId, double quantity, {String? note}) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    final used = b.partsUsed!.where((p) => p.partId == partId);
    if (used.isEmpty || used.first.quantity < quantity) {
      throw const ApiException('You can only return what was taken for this job.', statusCode: 409);
    }
    final part = inventory!.returnFromJob(partId, quantity, b.code);
    return _replace(bookingId, (b) => _with(b, b.status, b.history, partsUsed: _addUsage(b.partsUsed!, part, -quantity)));
  }

  static List<PartUsage> _addUsage(List<PartUsage> list, Part part, double change) {
    final old = list.where((p) => p.partId == part.id);
    final total = (old.isEmpty ? 0 : old.first.quantity) + change;
    return [
      for (final p in list)
        if (p.partId != part.id) p,
      if (total > 0) PartUsage(partId: part.id, name: part.name, unit: part.unit, quantity: total, sku: part.sku),
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Future<List<TimeSlot>> availability({required int garageId, required int serviceId, required DateTime date}) async =>
      slots;

  @override
  Future<Booking> create(BookingRequest r) async {
    final slot = slots.firstWhere((s) => s.time == r.time);
    if (!slot.available) {
      throw const ApiException('That time is fully booked.', statusCode: 409, fieldErrors: {'time': 'Full'});
    }
    final garage = garages.firstWhere((g) => g.id == r.garageId);
    final service = garage.services.firstWhere((s) => s.serviceId == r.serviceId);
    final vehicle = vehicles.vehicles.firstWhere((v) => v.id == r.vehicleId);
    final parts = r.time.split(':').map(int.parse).toList();
    final start = DateTime(r.date.year, r.date.month, r.date.day, parts[0], parts[1]);
    final id = _nextId++;
    final b = Booking(
      id: id,
      code: 'SVS-2026-$id',
      status: BookingStatus.pending,
      start: start,
      end: start.add(Duration(minutes: service.estimatedMinutes ?? 60)),
      serviceName: service.name,
      startingPrice: service.startingPrice,
      garageId: garage.id,
      garageName: garage.name,
      vehicleName: vehicle.displayName,
      vehicleRegistration: vehicle.registrationNumber,
      vehicleType: vehicle.type,
      customerName: 'Alex Morgan',
      issueDescription: r.issueDescription,
      nextStatuses: _transitions[role]![BookingStatus.pending]!,
      history: [BookingHistoryEntry(newStatus: BookingStatus.pending, changedAt: DateTime.now(), note: 'Booking requested')],
    );
    bookings.add(b);
    return b;
  }

  @override
  Future<List<Booking>> list() async => List.of(bookings);

  @override
  Future<Booking> details(int id) async => bookings.firstWhere((b) => b.id == id);

  @override
  Future<Booking> changeStatus(int id, BookingStatus status, {String? note}) async {
    final i = bookings.indexWhere((b) => b.id == id);
    final b = bookings[i];
    if (!(_transitions[role]![b.status] ?? const []).contains(status) ||
        role == 'mechanic' && b.mechanic?.status != AssignmentStatus.accepted ||
        status == BookingStatus.delivered && b.invoice?.status != InvoiceStatus.paid) {
      throw const ApiException("This booking can't be changed right now.", statusCode: 409);
    }
    final m = b.mechanic;
    final updated = _with(
      b,
      status,
      [
        ...b.history,
        BookingHistoryEntry(oldStatus: b.status, newStatus: status, note: note, changedAt: DateTime.now()),
      ],
      mechanic: status == BookingStatus.completed && m != null && m.status == AssignmentStatus.accepted
          ? BookingMechanic(id: m.id, fullName: m.fullName, status: AssignmentStatus.completed)
          : _keep,
    );
    bookings[i] = updated;
    return updated;
  }

  BookingHistoryEntry _entry(BookingStatus from, BookingStatus to, String note) =>
      BookingHistoryEntry(oldStatus: from, newStatus: to, note: note, changedAt: DateTime.now());

  @override
  Future<Booking> saveInspection(int bookingId, Inspection inspection) async {
    final i = bookings.indexWhere((b) => b.id == bookingId);
    final b = bookings[i];
    if (!b.canEditInspection) {
      throw const ApiException('Start the inspection first.', statusCode: 409);
    }
    if (inspection.summary.trim().length < 5) {
      throw const ApiException(
        'Please fix the highlighted fields.',
        statusCode: 400,
        fieldErrors: {'summary': 'Describe what you found (at least 5 characters).'},
      );
    }
    final saved = Inspection(
      summary: inspection.summary,
      odometerKm: inspection.odometerKm,
      findings: inspection.findings,
      inspectedAt: DateTime.now(),
      inspectedBy: role == 'mechanic' ? b.mechanic!.fullName : 'Alex Morgan',
    );
    final urgent = saved.count(FindingCondition.urgent);
    final updated = _with(b, b.status, [
      ...b.history,
      _entry(b.status, b.status, 'Inspection report saved${urgent > 0 ? ' ($urgent urgent)' : ''}'),
    ], inspection: saved);
    bookings[i] = updated;
    return updated;
  }

  @override
  Future<Booking> sendQuotation(int bookingId, QuotationDraft draft) async {
    final i = bookings.indexWhere((b) => b.id == bookingId);
    final b = bookings[i];
    if (role != 'garage_owner' || b.inspection == null || !_quotable.contains(b.status)) {
      throw const ApiException("A quotation can't be sent right now.", statusCode: 409);
    }
    lastDraft = draft;
    BookingStatus? resume;
    if (b.status == BookingStatus.approved || b.status == BookingStatus.inProgress) {
      resume = b.status;
    } else if (b.status == BookingStatus.quotationPending && b.latestQuotation != null) {
      resume = _resume[b.latestQuotation!.id];
    }
    final q = quotation(
      id: _nextQuoteId++,
      version: (b.latestQuotation?.version ?? 0) + 1,
      items: draft.items,
      taxPercent: draft.taxPercent,
      garageNote: draft.garageNote,
    );
    _resume[q.id] = resume;
    final older = [
      for (final o in b.quotations) o.status == QuotationStatus.sent ? _withStatus(o, QuotationStatus.expired) : o,
    ];
    final updated = _with(
      b,
      BookingStatus.quotationPending,
      [...b.history, _entry(b.status, BookingStatus.quotationPending, 'Quotation v${q.version} sent')],
      quotations: [q, ...older],
    );
    bookings[i] = updated;
    return updated;
  }

  @override
  Future<Booking> respondToQuotation(int bookingId, int quotationId, QuotationAnswer answer, {String? note}) async {
    final i = bookings.indexWhere((b) => b.id == bookingId);
    final b = bookings[i];
    final q = b.latestQuotation;
    if (role != 'customer' ||
        q == null ||
        q.id != quotationId ||
        b.status != BookingStatus.quotationPending ||
        q.status != QuotationStatus.sent) {
      throw const ApiException('This quotation has already been answered.', statusCode: 409);
    }
    if (answer == QuotationAnswer.revise && (note ?? '').trim().isEmpty) {
      throw const ApiException('Tell the garage what to change.', statusCode: 400);
    }
    final resume = _resume[q.id] ?? (b.approvedQuotation != null ? BookingStatus.approved : null);
    final BookingStatus status;
    if (answer == QuotationAnswer.approve) {
      status = resume == BookingStatus.inProgress ? BookingStatus.inProgress : BookingStatus.approved;
    } else {
      status = resume ?? (answer == QuotationAnswer.revise ? BookingStatus.inspection : BookingStatus.cancelled);
    }
    final answered = _withStatus(q, switch (answer) {
      QuotationAnswer.approve => QuotationStatus.approved,
      QuotationAnswer.revise => QuotationStatus.revisionRequested,
      QuotationAnswer.reject => QuotationStatus.rejected,
    }, customerNote: note);
    final updated = _with(
      b,
      status,
      [
        ...b.history,
        _entry(
          b.status,
          status,
          'Quotation v${q.version} ${switch (answer) {
            QuotationAnswer.approve => 'approved',
            QuotationAnswer.revise => 'sent back for changes',
            QuotationAnswer.reject => 'declined',
          }}',
        ),
      ],
      quotations: [answered, ...b.quotations.skip(1)],
    );
    bookings[i] = updated;
    return updated;
  }

  static Quotation _withStatus(Quotation q, QuotationStatus status, {String? customerNote}) => Quotation(
    id: q.id,
    version: q.version,
    status: status,
    items: q.items,
    laborTotal: q.laborTotal,
    partsTotal: q.partsTotal,
    otherCharges: q.otherCharges,
    subtotal: q.subtotal,
    taxPercent: q.taxPercent,
    taxAmount: q.taxAmount,
    grandTotal: q.grandTotal,
    estimatedMinutes: q.estimatedMinutes,
    validUntil: q.validUntil,
    garageNote: q.garageNote,
    customerNote: customerNote ?? q.customerNote,
    sentAt: q.sentAt,
  );

  /// Note the last progress update was posted with (for tests).
  int? lastProgress;

  @override
  Future<Booking> assignMechanic(int bookingId, int mechanicId, {String? note}) async {
    final i = bookings.indexWhere((b) => b.id == bookingId);
    final b = bookings[i];
    final name = mechanicNames[mechanicId];
    if (role != 'garage_owner' || !b.canAssignMechanic) {
      throw const ApiException("A mechanic can't be assigned right now.", statusCode: 409);
    }
    if (name == null) throw const ApiException('Choose one of your active mechanics.', statusCode: 400);
    final previous = b.mechanic != null && b.mechanic!.status != AssignmentStatus.completed ? b.mechanic!.fullName : null;
    final label = previous == null ? 'Assigned to $name' : 'Job moved from $previous to $name';
    final updated = _with(
      b,
      b.status,
      [...b.history, _entry(b.status, b.status, note == null ? label : '$label: $note')],
      mechanic: BookingMechanic(id: mechanicId, fullName: name, status: AssignmentStatus.assigned),
    );
    bookings[i] = updated;
    return updated;
  }

  @override
  Future<Booking?> respondToAssignment(int bookingId, {required bool accept, String? note}) async {
    final i = bookings.indexWhere((b) => b.id == bookingId);
    final b = bookings[i];
    if (!b.canRespondAssignment) throw const ApiException('This job has already been answered.', statusCode: 409);
    if (!accept && (note ?? '').trim().isEmpty) throw const ApiException('Tell the garage why.', statusCode: 400);
    final m = b.mechanic!;
    if (!accept) {
      bookings.removeAt(i); // no longer this mechanic's job
      return null;
    }
    final updated = _with(
      b,
      b.status,
      [...b.history, _entry(b.status, b.status, '${m.fullName} accepted the job')],
      mechanic: BookingMechanic(id: m.id, fullName: m.fullName, status: AssignmentStatus.accepted),
    );
    bookings[i] = updated;
    return updated;
  }

  @override
  Future<Booking> postRepairUpdate(int bookingId, String message, {int? progressPercent}) async {
    final i = bookings.indexWhere((b) => b.id == bookingId);
    final b = bookings[i];
    if (!b.canPostUpdate) {
      throw const ApiException('Progress can be posted once the quotation is approved.', statusCode: 409);
    }
    lastProgress = progressPercent;
    final update = RepairUpdate(
      message: message,
      progressPercent: progressPercent,
      updatedBy: role == 'mechanic' ? b.mechanic?.fullName : 'Alex Morgan',
      status: b.status,
      createdAt: DateTime.now(),
    );
    final updated = _with(b, b.status, b.history, repairUpdates: [update, ...b.repairUpdates]);
    bookings[i] = updated;
    return updated;
  }

  int _nextInvoiceId = 1;
  int _nextPaymentId = 1;

  Booking _replace(int bookingId, Booking Function(Booking b) change) {
    final i = bookings.indexWhere((b) => b.id == bookingId);
    return bookings[i] = change(bookings[i]);
  }

  @override
  Future<Booking> issueInvoice(int bookingId, InvoiceInput input) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    if (!b.canCreateInvoice) throw const ApiException('Mark the work completed before issuing the invoice.', statusCode: 409);
    if (input.discount > input.subtotal) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'discount_amount': 'The discount cannot be more than the subtotal.'});
    }
    lastInvoiceInput = input;
    final inv = invoiceFor(input, id: _nextInvoiceId++);
    return _replace(bookingId, (b) => _with(b, b.status, [
      ...b.history,
      _entry(b.status, b.status, 'Invoice ${inv.number} issued: BDT ${inv.total.toStringAsFixed(0)}'),
    ], invoice: inv));
  }

  @override
  Future<Booking> voidInvoice(int bookingId, String reason) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    if (!b.canVoidInvoice) throw const ApiException('An invoice with payments on it cannot be voided.', statusCode: 409);
    return _replace(bookingId, (b) => _with(b, b.status, [
      ...b.history,
      _entry(b.status, b.status, 'Invoice ${b.invoice!.number} voided: $reason'),
    ], invoice: null));
  }

  Invoice _pay(Invoice inv, Payment p) {
    final paid = p.status == PaymentStatus.succeeded ? inv.amountPaid + p.amount : inv.amountPaid;
    final full = paid >= inv.total;
    return Invoice(
      id: inv.id,
      number: inv.number,
      status: paid <= 0 ? InvoiceStatus.issued : full ? InvoiceStatus.paid : InvoiceStatus.partiallyPaid,
      items: inv.items,
      subtotal: inv.subtotal,
      discount: inv.discount,
      taxPercent: inv.taxPercent,
      taxAmount: inv.taxAmount,
      total: inv.total,
      amountPaid: paid,
      notes: inv.notes,
      issuedAt: inv.issuedAt,
      dueAt: inv.dueAt,
      paidAt: full ? DateTime.now() : null,
      payments: [p, ...inv.payments],
    );
  }

  @override
  Future<Booking> recordPayment(int bookingId, PaymentInput input) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    if (!b.canRecordPayment) throw const ApiException('This invoice is already paid.', statusCode: 409);
    if (input.amount > b.invoice!.balance) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'amount': 'That is more than is still owed.'});
    }
    final p = Payment(
      id: _nextPaymentId++,
      method: input.method,
      status: PaymentStatus.succeeded,
      amount: input.amount,
      reference: input.reference,
      note: input.note,
      recordedBy: 'Alex Morgan',
      createdAt: DateTime.now(),
    );
    return _replace(bookingId, (b) => _with(b, b.status, [
      ...b.history,
      _entry(b.status, b.status, 'BDT ${input.amount.toStringAsFixed(0)} paid in ${input.method.label.toLowerCase()}'),
    ], invoice: _pay(b.invoice!, p)));
  }

  @override
  Future<Booking> payOnline(int bookingId, PaymentMethod method, {bool simulateFailure = false}) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    if (!b.canPayOnline) throw const ApiException('This invoice is already paid.', statusCode: 409);
    final p = Payment(
      id: _nextPaymentId++,
      method: method,
      status: simulateFailure ? PaymentStatus.failed : PaymentStatus.succeeded,
      amount: b.invoice!.balance,
      online: true,
      reference: 'SBX-TEST${_nextPaymentId.toString().padLeft(2, '0')}',
      note: simulateFailure ? 'Declined by the sandbox gateway' : null,
      createdAt: DateTime.now(),
    );
    return _replace(bookingId, (b) => _with(b, b.status, b.history, invoice: _pay(b.invoice!, p)));
  }

  int _nextReviewId = 1;
  static String _stars(int n) => '$n star${n == 1 ? '' : 's'}';

  static Review _copyReview(Review r, {int? rating, String? comment, DateTime? updatedAt, String? reply}) => Review(
    id: r.id,
    rating: rating ?? r.rating,
    comment: comment ?? r.comment,
    customerName: r.customerName,
    serviceName: r.serviceName,
    vehicle: r.vehicle,
    createdAt: r.createdAt,
    updatedAt: updatedAt ?? r.updatedAt,
    reply: reply ?? r.reply,
    repliedAt: reply != null ? DateTime.now() : r.repliedAt,
    bookingId: r.bookingId,
  );

  static void _checkRating(ReviewInput input) {
    if (input.rating < 1 || input.rating > 5) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'rating': 'Choose from 1 to 5 stars.'});
    }
  }

  /// Last review the customer sent, as the app built it.
  ReviewInput? lastReviewInput;

  @override
  Future<Booking> submitReview(int bookingId, ReviewInput input) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    if (!b.canReview) throw const ApiException('You can review the garage once your vehicle is delivered.', statusCode: 409);
    _checkRating(input);
    lastReviewInput = input;
    final comment = input.comment.trim();
    final r = Review(
      id: _nextReviewId++,
      rating: input.rating,
      comment: comment.isEmpty ? null : comment,
      customerName: 'Alex M.',
      serviceName: b.serviceName,
      vehicle: b.vehicleName,
      createdAt: DateTime.now(),
    );
    return _replace(bookingId, (b) => _with(b, b.status, [
      ...b.history,
      _entry(b.status, b.status, 'Rated the garage ${_stars(input.rating)}'),
    ], review: r));
  }

  @override
  Future<Booking> editReview(int bookingId, ReviewInput input) async {
    final b = bookings.firstWhere((x) => x.id == bookingId);
    if (!b.canEditReview) throw const ApiException('Reviews can only be changed for 30 days.', statusCode: 409);
    _checkRating(input);
    lastReviewInput = input;
    final old = b.review!;
    final comment = input.comment.trim();
    final r = Review(
      id: old.id,
      rating: input.rating,
      comment: comment.isEmpty ? null : comment,
      customerName: old.customerName,
      serviceName: old.serviceName,
      vehicle: old.vehicle,
      createdAt: old.createdAt,
      updatedAt: DateTime.now(),
      reply: old.reply,
      repliedAt: old.repliedAt,
    );
    return _replace(bookingId, (b) => _with(b, b.status, [
      ...b.history,
      if (old.rating != input.rating)
        _entry(b.status, b.status, 'Changed the rating from ${_stars(old.rating)} to ${_stars(input.rating)}'),
    ], review: r));
  }

  @override
  Future<Booking> replyToReview(int bookingId, String reply) async {
    final found = bookings.where((x) => x.id == bookingId);
    if (found.isEmpty) throw const ApiException('Booking not found.', statusCode: 404);
    if (!found.first.canReplyReview) throw const ApiException('The customer has not reviewed this booking.', statusCode: 404);
    final list = garageApi?.reviewList;
    final i = list?.indexWhere((r) => r.bookingId == bookingId) ?? -1;
    if (i >= 0) list![i] = _copyReview(list[i], reply: reply);
    return _replace(bookingId, (b) => _with(b, b.status, b.history, review: _copyReview(b.review!, reply: reply)));
  }
}

/// In-memory stand-in for /api/admin, with the same status rules as the API.
class FakeAdminApi implements AdminApi {
  FakeAdminApi({List<AdminGarage>? garages, List<AdminUser>? users, List<AdminService>? services, List<ServiceRequest>? requests})
      : garageList = [...?garages],
        userList = [...?users],
        serviceList = [...?services],
        requestList = [...?requests];

  /// New services shops asked for (every status).
  final List<ServiceRequest> requestList;

  /// A shop's request as the API returns it.
  static ServiceRequest sampleRequest(int id, String name,
          {double price = 15000, int? minutes = 480, String garage = 'Greenline - Uttara', String? description,
          ServiceRequestStatus status = ServiceRequestStatus.pending, String? note, int? serviceId, String? serviceName}) =>
      ServiceRequest(
        id: id,
        name: name,
        description: description,
        startingPrice: price,
        estimatedMinutes: minutes,
        status: status,
        garageId: 2,
        garageName: garage,
        garageArea: 'Uttara',
        requestedBy: 'Rahim Uddin',
        adminNote: note,
        serviceId: serviceId,
        serviceName: serviceName,
        createdAt: DateTime(2026, 12, 10, 9),
      );

  ServiceRequest _answered(ServiceRequest r, ServiceRequestStatus status, {String? note, AdminService? service}) =>
      sampleRequest(r.id, r.name, price: r.startingPrice, minutes: r.estimatedMinutes, garage: r.garageName,
          description: r.description, status: status, note: note, serviceId: service?.id, serviceName: service?.name);

  ServiceRequest _pending(int id) {
    final r = requestList.firstWhere((x) => x.id == id);
    if (r.status != ServiceRequestStatus.pending) {
      throw ApiException('This request was already ${r.status.apiValue}.', statusCode: 409);
    }
    return r;
  }

  @override
  Future<(List<ServiceRequest>, int)> serviceRequests({ServiceRequestStatus status = ServiceRequestStatus.pending}) async => (
        requestList.where((r) => r.status == status).toList(),
        requestList.where((r) => r.status == ServiceRequestStatus.pending).length,
      );

  @override
  Future<ServiceRequest> approveServiceRequest(int id, ServiceApproval approval) async {
    final r = _pending(id);
    AdminService service;
    if (approval.existingServiceId != null) {
      service = serviceList.firstWhere((s) => s.id == approval.existingServiceId);
      _log('service_request_matched', 'service', service.id, service.name, 'Requested by ${r.garageName}');
    } else {
      _checkName(approval.name!);
      service = AdminService(id: _nextId++, name: approval.name!.trim(), description: approval.description, isActive: true, garageCount: 1);
      serviceList.add(service);
      _log('service_request_approved', 'service', service.id, service.name, 'Requested by ${r.garageName}');
    }
    final done = _answered(r, ServiceRequestStatus.approved, note: approval.note, service: service);
    requestList[requestList.indexOf(r)] = done;
    return done;
  }

  @override
  Future<ServiceRequest> rejectServiceRequest(int id, String note) async {
    final r = _pending(id);
    final done = _answered(r, ServiceRequestStatus.rejected, note: note);
    requestList[requestList.indexOf(r)] = done;
    _log('service_request_rejected', 'service_request', r.id, r.name, note);
    return done;
  }

  final List<AdminGarage> garageList;
  final List<AdminUser> userList;
  final List<AdminService> serviceList;
  final List<AuditEntry> log = [];
  int _nextId = 500;

  static const _transitions = {
    GarageStatus.pending: [GarageStatus.verified, GarageStatus.rejected],
    GarageStatus.verified: [GarageStatus.suspended],
    GarageStatus.suspended: [GarageStatus.verified],
    GarageStatus.rejected: [GarageStatus.verified],
  };

  /// A garage as the admin API returns it.
  static AdminGarage sampleGarage({
    required int id,
    required String name,
    GarageStatus status = GarageStatus.pending,
    String? note,
    String area = 'Dhanmondi',
    String ownerName = 'Rahim Uddin',
  }) {
    return AdminGarage(
      garage: Garage(
        id: id,
        name: name,
        businessPhone: '01812345678',
        address: 'House 21, Road 7',
        area: area,
        status: status,
        statusNote: note,
        services: const [OfferedService(serviceId: 1, name: 'Oil & filter change', startingPrice: 2500)],
      ),
      ownerName: ownerName,
      ownerEmail: 'owner$id@example.com',
      serviceCount: 1,
      createdAt: DateTime(2026, 12, 1),
      nextStatuses: _transitions[status]!,
    );
  }

  void _log(String action, String type, int id, String label, String? note) => log.insert(
        0,
        AuditEntry(
          id: _nextId++,
          action: action,
          targetType: type,
          targetId: id,
          targetLabel: label,
          note: note,
          actorName: 'Alex Morgan',
          createdAt: DateTime.now(),
        ),
      );

  @override
  Future<AdminOverview> overview() async => AdminOverview(
        garagesByStatus: {
          for (final s in GarageStatus.values) s: garageList.where((g) => g.status == s).length,
        },
        usersByRole: {for (final r in UserRole.values) r: userList.where((u) => u.role == r).length},
        inactiveUsers: userList.where((u) => !u.isActive).length,
        totalUsers: userList.length,
        bookingsTotal: 12,
        bookingsToday: 3,
        bookingsActive: 5,
        bookingsCompleted: 6,
        servicesActive: serviceList.where((s) => s.isActive).length,
        servicesTotal: serviceList.length,
        pendingServiceRequests: requestList.where((r) => r.status == ServiceRequestStatus.pending).length,
        recentActivity: log.take(5).toList(),
      );

  @override
  Future<List<AuditEntry>> auditLog({String? targetType}) async =>
      log.where((e) => targetType == null || e.targetType == targetType).toList();

  @override
  Future<List<AdminGarage>> garages({GarageStatus? status, String search = ''}) async {
    final q = search.trim().toLowerCase();
    return garageList
        .where((g) => status == null || g.status == status)
        .where((g) => q.isEmpty || g.garage.name.toLowerCase().contains(q) || (g.garage.area ?? '').toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<AdminGarage> garage(int id) async {
    final g = garageList.firstWhere((g) => g.id == id);
    return AdminGarage(
      garage: g.garage,
      ownerName: g.ownerName,
      ownerEmail: g.ownerEmail,
      serviceCount: g.serviceCount,
      createdAt: g.createdAt,
      nextStatuses: g.nextStatuses,
      history: log.where((e) => e.targetType == 'garage' && e.targetId == id).toList(),
    );
  }

  @override
  Future<AdminGarage> setGarageStatus(int id, GarageStatus status, {String? note}) async {
    final i = garageList.indexWhere((g) => g.id == id);
    final g = garageList[i];
    if (!_transitions[g.status]!.contains(status)) {
      throw const ApiException("This garage can't be changed to that status.", statusCode: 409);
    }
    if ((status == GarageStatus.rejected || status == GarageStatus.suspended) && (note ?? '').trim().isEmpty) {
      throw const ApiException('Give a reason.', statusCode: 400, fieldErrors: {'note': 'Enter a reason.'});
    }
    final action = status == GarageStatus.verified && g.status == GarageStatus.suspended
        ? 'garage_reinstated'
        : 'garage_${status.apiValue}';
    garageList[i] = sampleGarage(
      id: id,
      name: g.garage.name,
      status: status,
      note: status == GarageStatus.verified ? null : note,
      area: g.garage.area ?? '',
      ownerName: g.ownerName,
    );
    _log(action, 'garage', id, g.garage.name, note?.trim().isEmpty ?? true ? null : note);
    return garage(id);
  }

  @override
  Future<List<AdminUser>> users({UserRole? role, bool? active, String search = ''}) async {
    final q = search.trim().toLowerCase();
    return userList
        .where((u) => role == null || u.role == role)
        .where((u) => active == null || u.isActive == active)
        .where((u) => q.isEmpty || u.fullName.toLowerCase().contains(q) || u.email.contains(q))
        .toList();
  }

  @override
  Future<AdminUser> setUserActive(int id, bool active, {String? note}) async {
    final i = userList.indexWhere((u) => u.id == id);
    final u = userList[i];
    if (u.role == UserRole.admin) {
      throw const ApiException("Admin accounts can't be changed here.", statusCode: 409);
    }
    if (!active && (note ?? '').trim().isEmpty) {
      throw const ApiException('Give a reason.', statusCode: 400);
    }
    userList[i] = u.copyWith(isActive: active);
    _log(active ? 'user_activated' : 'user_deactivated', 'user', id, u.fullName, note);
    return userList[i];
  }

  @override
  Future<List<AdminService>> services() async => List.of(serviceList);

  void _checkName(String name, {int? exceptId}) {
    if (serviceList.any((s) => s.name.toLowerCase() == name.trim().toLowerCase() && s.id != exceptId)) {
      throw const ApiException(
        'A service with this name already exists.',
        statusCode: 409,
        fieldErrors: {'name': 'A service with this name already exists.'},
      );
    }
  }

  @override
  Future<AdminService> createService(ServiceInput input) async {
    _checkName(input.name);
    final s = AdminService(id: _nextId++, name: input.name.trim(), description: input.description, isActive: true);
    serviceList.add(s);
    _log('service_created', 'service', s.id, s.name, null);
    return s;
  }

  @override
  Future<AdminService> updateService(int id, ServiceInput input) async {
    _checkName(input.name, exceptId: id);
    final i = serviceList.indexWhere((s) => s.id == id);
    final old = serviceList[i];
    final s = AdminService(
      id: id,
      name: input.name.trim(),
      description: input.description,
      isActive: input.isActive,
      garageCount: old.garageCount,
    );
    serviceList[i] = s;
    _log(old.isActive && !s.isActive ? 'service_hidden' : 'service_updated', 'service', id, s.name, null);
    return s;
  }
}

/// In-memory stand-in for /api/inventory, with the API's stock rules:
/// stock never goes below zero, low = at or below the minimum.
class FakeInventoryApi implements InventoryApi {
  FakeInventoryApi({List<Part>? parts, this.canManage = true}) : stored = [...?parts] {
    for (final p in stored) {
      movements[p.id] = [
        if (p.onHand > 0)
          StockMovement(id: _nextMovementId++, type: MovementType.stockIn, quantity: p.onHand, quantityAfter: p.onHand, note: 'Opening stock'),
      ];
    }
  }

  /// A part as the API sends it, with the status worked out.
  static Part makePart(
    int id,
    String name, {
    String unit = 'piece',
    double onHand = 0,
    double minimum = 0,
    String? sku,
    double? unitCost,
    double? sellingPrice,
    String? supplierName,
    String? supplierPhone,
    bool active = true,
    bool listed = false,
    double? salePrice,
    ProductCategory? category,
    String? description,
    List<ProductPhoto> photos = const [],
  }) => Part(
    id: id,
    name: name,
    unit: unit,
    onHand: onHand,
    minimum: minimum,
    sku: sku,
    unitCost: unitCost,
    sellingPrice: sellingPrice,
    supplierName: supplierName,
    supplierPhone: supplierPhone,
    active: active,
    status: onHand <= 0
        ? StockStatus.out
        : minimum > 0 && onHand <= minimum
        ? StockStatus.low
        : StockStatus.ok,
    stockValue: unitCost == null ? null : unitCost * onHand,
    listed: listed,
    salePrice: salePrice,
    category: category,
    description: description,
    photos: photos,
  );

  final List<Part> stored;
  int _nextPhotoId = 1;
  final List<PickedPhoto> uploaded = [];
  final Map<int, List<StockMovement>> movements = {};
  final bool canManage;
  int _nextId = 100;
  int _nextMovementId = 1;
  MovementInput? lastMovement;

  Part _find(int id) => stored.firstWhere(
    (p) => p.id == id,
    orElse: () => throw const ApiException('Part not found.', statusCode: 404),
  );

  Part _copy(Part p,
          {double? onHand, bool? active, PartInput? input, double? unitCost, String? supplier, List<ProductPhoto>? photos}) =>
      makePart(
    p.id,
    input?.name.trim() ?? p.name,
    unit: input?.unit.trim() ?? p.unit,
    onHand: onHand ?? p.onHand,
    minimum: input?.minimum ?? p.minimum,
    sku: input == null ? p.sku : (input.sku.trim().isEmpty ? null : input.sku.trim().toUpperCase()),
    unitCost: unitCost ?? (input == null ? p.unitCost : input.unitCost),
    sellingPrice: input == null ? p.sellingPrice : input.sellingPrice,
    supplierName: supplier ?? (input == null ? p.supplierName : (input.supplierName.trim().isEmpty ? null : input.supplierName.trim())),
    supplierPhone: input == null ? p.supplierPhone : (input.supplierPhone.trim().isEmpty ? null : input.supplierPhone.trim()),
    active: active ?? input?.active ?? p.active,
    listed: input?.listed ?? p.listed,
    salePrice: input == null ? p.salePrice : input.salePrice,
    category: input == null ? p.category : input.category,
    description: input == null ? p.description : (input.description.trim().isEmpty ? null : input.description.trim()),
    photos: photos ?? p.photos,
  );

  void _checkSku(PartInput input, {int? exceptId}) {
    if (input.listed && (input.sellingPrice ?? 0) <= 0) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'selling_price': 'Set a price to show this part in the shop.'});
    }
    final sale = input.salePrice;
    if (sale != null && (input.sellingPrice == null || sale >= input.sellingPrice!)) {
      throw const ApiException('Please fix the highlighted fields.',
          statusCode: 400, fieldErrors: {'sale_price': 'The sale price must be below the normal price.'});
    }
    final sku = input.sku.trim().toUpperCase();
    if (sku.isNotEmpty && stored.any((p) => p.sku == sku && p.id != exceptId)) {
      throw const ApiException('Another part already uses this code.',
          statusCode: 409, fieldErrors: {'sku': 'Another part already uses this code.'});
    }
    if (input.name.trim().length < 2) {
      throw const ApiException('Please fix the highlighted fields.', statusCode: 400, fieldErrors: {'name': 'Enter the part name.'});
    }
  }

  /// Changes stock like moveStock on the server.
  Part _move(int id, MovementType type, double change, {String? note, String? bookingCode, double? unitCost, String? supplier}) {
    final p = _find(id);
    final after = p.onHand + change;
    if (after < 0) {
      final left = 'Only ${p.qty(p.onHand)} in stock.';
      throw ApiException(left, statusCode: 409, fieldErrors: {'quantity': left});
    }
    final updated = _copy(p, onHand: after, unitCost: unitCost, supplier: supplier);
    stored[stored.indexOf(p)] = updated;
    movements.putIfAbsent(id, () => []).insert(
      0,
      StockMovement(
        id: _nextMovementId++,
        type: type,
        quantity: change,
        quantityAfter: after,
        note: note,
        bookingCode: bookingCode,
        unitCost: unitCost,
        supplierName: supplier,
        recordedBy: 'Alex Morgan',
        createdAt: DateTime.now(),
      ),
    );
    return updated;
  }

  Part takeForJob(int partId, double quantity, String code) =>
      _move(partId, MovementType.stockOut, -quantity, note: 'Used on $code', bookingCode: code);

  Part returnFromJob(int partId, double quantity, String code) =>
      _move(partId, MovementType.stockIn, quantity, note: 'Returned from $code', bookingCode: code);

  InventorySummary _summary() {
    final active = stored.where((p) => p.active);
    return InventorySummary(
      parts: active.length,
      lowStock: active.where((p) => p.status == StockStatus.low).length,
      outOfStock: active.where((p) => p.status == StockStatus.out).length,
      stockValue: active.fold(0.0, (a, p) => a + (p.stockValue ?? 0)),
    );
  }

  @override
  Future<InventoryList> list({String search = '', PartFilter filter = PartFilter.all}) async {
    final q = search.trim().toLowerCase();
    final parts = stored.where((p) {
      if (filter == PartFilter.archived ? p.active : !p.active) return false;
      if (filter == PartFilter.low && !p.needsRestock) return false;
      if (filter == PartFilter.listed && !p.listed) return false;
      return q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          (p.sku ?? '').toLowerCase().contains(q) ||
          (p.supplierName ?? '').toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return InventoryList(parts: parts, summary: _summary(), canManage: canManage);
  }

  @override
  Future<InventorySummary> summary() async => _summary();

  @override
  Future<(Part, List<StockMovement>)> part(int id) async => (_find(id), List<StockMovement>.of(movements[id] ?? const []));

  @override
  Future<Part> create(PartInput input) async {
    _checkSku(input);
    final p = _copy(makePart(_nextId++, input.name.trim()), input: input, onHand: 0);
    stored.add(p);
    movements[p.id] = [];
    if (input.openingQuantity > 0) {
      return _move(p.id, MovementType.stockIn, input.openingQuantity, note: 'Opening stock', unitCost: input.unitCost);
    }
    return p;
  }

  @override
  Future<Part> update(int id, PartInput input) async {
    final p = _find(id);
    _checkSku(input, exceptId: id);
    final updated = _copy(p, input: input);
    stored[stored.indexOf(p)] = updated;
    return updated;
  }

  @override
  Future<void> archive(int id) async {
    final p = _find(id);
    stored[stored.indexOf(p)] = _copy(p, active: false);
  }

  Part _setPhotos(int partId, List<ProductPhoto> photos) {
    final p = _find(partId);
    final updated = _copy(p, photos: photos);
    stored[stored.indexOf(p)] = updated;
    return updated;
  }

  @override
  Future<Part> addPhoto(int partId, PickedPhoto photo) async {
    final p = _find(partId);
    if (p.photos.length >= 6) {
      throw const ApiException('A product can have up to 6 photos. Remove one first.', statusCode: 409);
    }
    uploaded.add(photo);
    final id = _nextPhotoId++;
    return _setPhotos(partId, [...p.photos, ProductPhoto(id: id, url: '/uploads/products/photo-$id.jpg')]);
  }

  @override
  Future<Part> makeCover(int partId, int photoId) async {
    final photos = [..._find(partId).photos];
    final photo = photos.firstWhere((ph) => ph.id == photoId);
    return _setPhotos(partId, [photo, ...photos..remove(photo)]);
  }

  @override
  Future<Part> removePhoto(int partId, int photoId) async =>
      _setPhotos(partId, _find(partId).photos.where((ph) => ph.id != photoId).toList());

  @override
  Future<(Part, List<StockMovement>)> move(int id, MovementInput input) async {
    lastMovement = input;
    final p = _find(id);
    if (input.type == MovementType.adjustment) {
      final change = input.countedQuantity! - p.onHand;
      if (change == 0) {
        throw ApiException('Nothing to change.',
            statusCode: 400, fieldErrors: {'counted_quantity': 'The stock is already ${p.qty(p.onHand)}.'});
      }
      _move(id, input.type, change, note: input.note);
    } else {
      _move(
        id,
        input.type,
        input.type == MovementType.stockOut ? -input.quantity! : input.quantity!,
        note: input.note.trim().isEmpty ? null : input.note.trim(),
        unitCost: input.unitCost,
        supplier: input.supplierName.trim().isEmpty ? null : input.supplierName.trim(),
      );
    }
    return part(id);
  }
}

/// The phone's position for tests: [here], or an error like a denied permission.
class FakeLocationService implements LocationService {
  FakeLocationService({this.here, this.error});

  GeoPoint? here;
  String? error;
  int calls = 0;

  @override
  Future<GeoPoint> current() async {
    calls++;
    if (error != null) throw LocationException(error!);
    return here ?? GeoPoint.dhaka;
  }
}

/// The shop catalogue for tests; filters and sorts like the API.
class FakeProductApi implements ProductApi {
  FakeProductApi({List<Product>? products}) : stored = [...?products];

  final List<Product> stored;
  int searches = 0;
  GeoPoint? lastNear;
  ProductSort? lastSort;

  /// A product as the API sends it.
  static Product make(
    int id,
    String name, {
    double price = 1000,
    double? salePrice,
    ProductCategory? category,
    String? description,
    bool inStock = true,
    double? fewLeft,
    List<ProductPhoto> photos = const [],
    int shopId = 1,
    String shopName = 'Greenline Auto Care',
    GeoPoint? shopLocation = const GeoPoint(23.7465, 90.376),
    String? whatsApp = '01811111111',
    String phone = '01811111111',
    DeliveryTerms delivery = const DeliveryTerms.none(),
  }) => Product(
    id: id,
    name: name,
    price: price,
    salePrice: salePrice,
    category: category,
    description: description,
    inStock: inStock,
    fewLeft: fewLeft,
    photos: photos,
    shop: ProductShop(
      id: shopId,
      name: shopName,
      area: 'Dhanmondi',
      phone: phone,
      whatsApp: whatsApp,
      location: shopLocation,
      delivery: delivery,
    ),
  );

  Product _withDistance(Product p, GeoPoint? near) {
    final s = p.shop;
    if (near == null || s.location == null) return p;
    return Product(
      id: p.id,
      name: p.name,
      price: p.price,
      salePrice: p.salePrice,
      description: p.description,
      category: p.category,
      unit: p.unit,
      inStock: p.inStock,
      fewLeft: p.fewLeft,
      photos: p.photos,
      shop: ProductShop(
        id: s.id,
        name: s.name,
        area: s.area,
        address: s.address,
        phone: s.phone,
        whatsApp: s.whatsApp,
        location: s.location,
        distanceKm: near.distanceTo(s.location!),
        rating: s.rating,
        reviewCount: s.reviewCount,
        delivery: s.delivery,
      ),
    );
  }

  @override
  Future<List<Product>> search({
    String query = '',
    ProductCategory? category,
    int? garageId,
    GeoPoint? near,
    double? maxKm,
    bool onSale = false,
    ProductSort? sort,
  }) async {
    searches++;
    lastNear = near;
    lastSort = sort;
    final q = query.trim().toLowerCase();
    final list = stored
        .where((p) =>
            (q.isEmpty || p.name.toLowerCase().contains(q) || p.shop.name.toLowerCase().contains(q)) &&
            (category == null || p.category == category) &&
            (garageId == null || p.shop.id == garageId) &&
            (!onSale || p.salePrice != null))
        .map((p) => _withDistance(p, near))
        .toList();
    final order = sort ?? (near != null ? ProductSort.nearest : ProductSort.newest);
    switch (order) {
      case ProductSort.nearest:
        list.sort((a, b) => (a.shop.distanceKm ?? 1e9).compareTo(b.shop.distanceKm ?? 1e9));
      case ProductSort.priceLow:
        list.sort((a, b) => a.finalPrice.compareTo(b.finalPrice));
      case ProductSort.priceHigh:
        list.sort((a, b) => b.finalPrice.compareTo(a.finalPrice));
      case ProductSort.discount:
        list.sort((a, b) => (b.discount ?? 0).compareTo(a.discount ?? 0));
      case ProductSort.newest:
        list.sort((a, b) => b.id.compareTo(a.id));
    }
    return list;
  }

  @override
  Future<Product> details(int id, {GeoPoint? near}) async => _withDistance(
    stored.firstWhere(
      (p) => p.id == id,
      orElse: () => throw const ApiException('This product is no longer in the shop.', statusCode: 404),
    ),
    near,
  );
}

/// Orders kept in memory. [shopSide] answers as the shop owner would see
/// them (actions for the shop), otherwise as the customer.
class FakeOrderApi implements OrderApi {
  FakeOrderApi({this.products = const [], this.shopSide = false});

  /// Products that can be ordered (prices and shops come from here).
  final List<Product> products;
  final bool shopSide;
  final List<ShopOrder> orders = [];
  final List<CheckoutInput> placed = [];
  final List<String> requestIds = [];

  /// The next order is placed, but the answer never reaches the app.
  bool loseNextAnswer = false;
  final Map<String, ShopOrder> _byRequest = {};
  int _next = 1;

  /// Adds an order as if a customer had placed it.
  ShopOrder seed({
    required List<(String, double, int)> items,
    Fulfilment fulfilment = Fulfilment.pickup,
    OrderPayMethod pay = OrderPayMethod.cash,
    double fee = 0,
    String customer = 'Rina Akter',
  }) {
    final total = items.fold<double>(0, (s, i) => s + i.$2 * i.$3);
    final o = _build(
      id: _next++,
      items: [for (final i in items) OrderItem(name: i.$1, unit: 'piece', unitPrice: i.$2, originalPrice: i.$2, quantity: i.$3, lineTotal: i.$2 * i.$3)],
      itemsTotal: total,
      fee: fee,
      fulfilment: fulfilment,
      payment: OrderPayment(method: pay, status: OrderPayStatus.unpaid),
      customer: customer,
      phone: '01799999999',
      address: fulfilment == Fulfilment.delivery ? 'Flat 4B, Road 2, Dhanmondi' : null,
      status: OrderStatus.placed,
      shop: const OrderShop(id: 1, name: 'Greenline Auto Care', address: 'House 21, Road 7, Dhanmondi', phone: '01811111111'),
    );
    orders.add(o);
    return o;
  }

  OrderActions _actions(OrderStatus s, Fulfilment f, OrderPayment p) {
    final active = s.isActive;
    if (!shopSide) {
      return OrderActions(
        canPay: p.method == OrderPayMethod.online && p.status == OrderPayStatus.unpaid && active,
        canCancel: s == OrderStatus.placed,
      );
    }
    final next = switch (s) {
      OrderStatus.placed => OrderStatus.confirmed,
      OrderStatus.confirmed => f == Fulfilment.pickup ? OrderStatus.ready : OrderStatus.outForDelivery,
      OrderStatus.ready || OrderStatus.outForDelivery => OrderStatus.completed,
      _ => null,
    };
    final finishing = s == OrderStatus.ready || s == OrderStatus.outForDelivery;
    return OrderActions(
      nextStatus: next,
      canComplete: finishing && p.isPaid,
      canMarkCash: p.method == OrderPayMethod.cash && !p.isPaid && active && s != OrderStatus.placed,
      canCancel: active,
    );
  }

  ShopOrder _build({
    required int id,
    required List<OrderItem> items,
    required double itemsTotal,
    required double fee,
    required Fulfilment fulfilment,
    required OrderPayment payment,
    required String customer,
    required String phone,
    required OrderStatus status,
    required OrderShop shop,
    String? address,
    String? note,
    String? cancelReason,
    bool cancelledByShop = false,
    List<OrderHistoryEntry> history = const [],
  }) => ShopOrder(
    id: id,
    code: 'ORD-2026-${id.toString().padLeft(5, '0')}',
    status: status,
    fulfilment: fulfilment,
    itemsTotal: itemsTotal,
    deliveryFee: fee,
    total: itemsTotal + fee,
    payment: payment,
    shop: shop,
    customerName: customer,
    contactPhone: phone,
    deliveryAddress: address,
    note: note,
    cancelReason: cancelReason,
    cancelledByShop: cancelledByShop,
    itemCount: items.length,
    unitCount: items.fold(0, (s, i) => s + i.quantity),
    firstItem: items.isEmpty ? null : items.first.name,
    items: items,
    history: history.isEmpty ? [OrderHistoryEntry(status: status, note: 'Order placed', at: DateTime.now())] : history,
    actions: _actions(status, fulfilment, payment),
    createdAt: DateTime.now(),
  );

  ShopOrder _copy(ShopOrder o, {OrderStatus? status, OrderPayment? payment, String? cancelReason, String? note}) => _build(
    id: o.id,
    items: o.items,
    itemsTotal: o.itemsTotal,
    fee: o.deliveryFee,
    fulfilment: o.fulfilment,
    payment: payment ?? o.payment,
    customer: o.customerName,
    phone: o.contactPhone,
    status: status ?? o.status,
    shop: o.shop,
    address: o.deliveryAddress,
    note: o.note,
    cancelReason: cancelReason ?? o.cancelReason,
    cancelledByShop: shopSide && status == OrderStatus.cancelled,
    history: [...o.history, OrderHistoryEntry(status: status ?? o.status, note: note, at: DateTime.now())],
  );

  void _replace(ShopOrder o) => orders[orders.indexWhere((x) => x.id == o.id)] = o;

  ShopOrder _find(int id) => orders.firstWhere((o) => o.id == id,
      orElse: () => throw const ApiException('Order not found.', statusCode: 404));

  @override
  Future<OrderList> list({OrderFilter? filter}) async {
    bool keep(ShopOrder o) => switch (filter) {
      OrderFilter.active => o.status.isActive,
      OrderFilter.completed => o.status == OrderStatus.completed,
      OrderFilter.cancelled => o.status == OrderStatus.cancelled,
      null => true,
    };
    return OrderList(
      orders: orders.reversed.where(keep).toList(),
      newCount: orders.where((o) => o.status == OrderStatus.placed).length,
      activeCount: orders.where((o) => o.status.isActive).length,
    );
  }

  @override
  Future<ShopOrder> get(int id) async => _find(id);

  @override
  Future<ShopOrder> place(CheckoutInput input, {required String requestId}) async {
    requestIds.add(requestId);
    final same = _byRequest[requestId];
    if (same != null) return same;
    placed.add(input);
    final lines = [
      for (final l in input.lines)
        () {
          final p = products.firstWhere((p) => p.id == l.productId);
          return OrderItem(
            productId: p.id, name: p.name, unit: p.unit, unitPrice: p.finalPrice, originalPrice: p.price,
            quantity: l.quantity, lineTotal: p.finalPrice * l.quantity, discount: p.discount,
          );
        }(),
    ];
    final shop = products.firstWhere((p) => p.shop.id == input.shopId).shop;
    final o = _build(
      id: _next++,
      items: lines,
      itemsTotal: lines.fold(0, (s, l) => s + l.lineTotal),
      fee: input.fulfilment == Fulfilment.delivery ? shop.delivery.fee : 0,
      fulfilment: input.fulfilment,
      payment: OrderPayment(method: input.payMethod, status: OrderPayStatus.unpaid),
      customer: 'Alex Morgan',
      phone: input.contactPhone,
      address: input.deliveryAddress,
      note: input.note,
      status: OrderStatus.placed,
      shop: OrderShop(id: shop.id, name: shop.name, address: shop.address, phone: shop.phone, location: shop.location),
    );
    orders.add(o);
    _byRequest[requestId] = o;
    if (loseNextAnswer) {
      loseNextAnswer = false;
      throw const ApiException('The server took too long to respond. Please try again.');
    }
    return o;
  }

  @override
  Future<ShopOrder> setStatus(int id, OrderStatus status, {String? reason}) async {
    final o = _find(id);
    if (status == OrderStatus.cancelled) {
      if (!o.actions.canCancel) throw const ApiException('This order can no longer be cancelled.', statusCode: 409);
      final refunded = o.payment.isPaid
          ? OrderPayment(method: o.payment.method, status: OrderPayStatus.refunded, via: o.payment.via, reference: o.payment.reference)
          : null;
      final c = _copy(o, status: status, payment: refunded, cancelReason: reason, note: 'Cancelled');
      _replace(c);
      return c;
    }
    if (status != o.actions.nextStatus || (status == OrderStatus.completed && !o.actions.canComplete)) {
      throw const ApiException('Not allowed now.', statusCode: 409);
    }
    final c = _copy(o, status: status, note: status.label);
    _replace(c);
    return c;
  }

  @override
  Future<ShopOrder> cashReceived(int id) async {
    final o = _find(id);
    if (!o.actions.canMarkCash) throw const ApiException('Confirm the order before recording cash.', statusCode: 409);
    final c = _copy(o, payment: OrderPayment(method: o.payment.method, status: OrderPayStatus.paid, paidAt: DateTime.now()), note: 'Cash received');
    _replace(c);
    return c;
  }

  @override
  Future<ShopOrder> pay(int id, OnlinePayVia via, {bool simulateFailure = false}) async {
    final o = _find(id);
    if (simulateFailure) throw const ApiException('The payment was declined (sandbox). Nothing was charged; try again.', statusCode: 402);
    final c = _copy(
      o,
      payment: OrderPayment(method: o.payment.method, status: OrderPayStatus.paid, via: via, reference: 'SBX-TEST01', paidAt: DateTime.now()),
      note: 'Paid online',
    );
    _replace(c);
    return c;
  }
}

/// One fake conversation and its messages.
class FakeChat {
  FakeChat(this.conversation);

  Conversation conversation;
  final List<ChatMessage> messages = [];

  /// The other side has read up to this message id.
  int seenUpTo = 0;
}

/// Chats kept in memory. The signed-in user is "me"; [receive] adds a
/// message from the other side (the shop for a customer, or the customer).
class FakeChatApi implements ChatApi {
  FakeChatApi({this.shops = const {}, this.pageSize = 50});

  /// Shops a customer can open a chat with: id -> name.
  final Map<int, String> shops;
  final int pageSize;
  final Map<int, FakeChat> chats = {};
  int _nextChat = 1;
  int _nextMessage = 1;
  final List<(int, String, int?)> sent = [];
  Set<int> closedShops = {};

  Conversation _conversation(int id, int garageId, String garageName, {String customer = 'Alex Morgan'}) => Conversation(
    id: id,
    garageId: garageId,
    garageName: garageName,
    garageArea: 'Dhanmondi',
    garagePhone: '01811111111',
    garageWhatsApp: '01811111111',
    customerName: customer,
    garageOpen: !closedShops.contains(garageId),
  );

  /// Adds a chat (e.g. for a shop owner) without messages.
  FakeChat addChat(int garageId, String garageName, {String customer = 'Alex Morgan'}) {
    final id = _nextChat++;
    return chats[id] = FakeChat(_conversation(id, garageId, garageName, customer: customer));
  }

  ChatMessage _add(FakeChat chat, String body, {required bool fromMe, ChatProduct? product, String? sender}) {
    final m = ChatMessage(
      id: _nextMessage++,
      body: body,
      fromMe: fromMe,
      senderName: sender,
      product: product,
      createdAt: DateTime.now(),
    );
    chat.messages.add(m);
    return m;
  }

  /// A message from the other side, unread until the chat is opened.
  ChatMessage receive(int chatId, String body, {ChatProduct? product}) =>
      _add(chats[chatId]!, body, fromMe: false, product: product, sender: 'Them');

  int _unreadOf(FakeChat c) => c.messages.where((m) => !m.fromMe && m.id > _readUpTo[c.conversation.id]!).length;
  final Map<int, int> _readUpTo = {};

  Conversation _withLast(FakeChat c) {
    final last = c.messages.isEmpty ? null : c.messages.last;
    final cv = c.conversation;
    _readUpTo.putIfAbsent(cv.id, () => 0);
    return Conversation(
      id: cv.id,
      garageId: cv.garageId,
      garageName: cv.garageName,
      garageArea: cv.garageArea,
      garagePhone: cv.garagePhone,
      garageWhatsApp: cv.garageWhatsApp,
      customerName: cv.customerName,
      garageOpen: !closedShops.contains(cv.garageId),
      lastMessage: last == null
          ? null
          : ChatPreview(body: last.body, fromMe: last.fromMe, hasProduct: last.product != null, createdAt: last.createdAt),
      unread: _unreadOf(c),
    );
  }

  @override
  Future<(List<Conversation>, int)> conversations() async {
    final list = chats.values.where((c) => c.messages.isNotEmpty).map(_withLast).toList()
      ..sort((a, b) => b.lastMessage!.createdAt!.compareTo(a.lastMessage!.createdAt!));
    return (list, list.fold(0, (n, c) => n + c.unread));
  }

  @override
  Future<int> unread() async => (await conversations()).$2;

  @override
  Future<(Conversation, ChatMessage?)> open(int garageId, {String? body, int? productId}) async {
    final name = shops[garageId];
    if (name == null) throw const ApiException('Shop not found.', statusCode: 404);
    final chat = chats.values.where((c) => c.conversation.garageId == garageId).firstOrNull ?? addChat(garageId, name);
    final m = body == null ? null : await send(chat.conversation.id, body, productId: productId);
    return (_withLast(chat), m);
  }

  @override
  Future<ChatPage> messages(int conversationId, {int? after, int? before}) async {
    final chat = chats[conversationId];
    if (chat == null) throw const ApiException('Chat not found.', statusCode: 404);
    final all = chat.messages;
    List<ChatMessage> page;
    var hasMore = false;
    if (after != null) {
      page = all.where((m) => m.id > after).toList();
    } else {
      final older = before == null ? all : all.where((m) => m.id < before).toList();
      hasMore = older.length > pageSize;
      page = older.sublist(older.length - (hasMore ? pageSize : older.length));
    }
    if (all.isNotEmpty) _readUpTo[conversationId] = all.last.id;
    return ChatPage(conversation: _withLast(chat), messages: page, hasMore: hasMore, seenUpTo: chat.seenUpTo);
  }

  @override
  Future<ChatMessage> send(int conversationId, String body, {int? productId}) async {
    final chat = chats[conversationId]!;
    if (closedShops.contains(chat.conversation.garageId)) {
      throw const ApiException('This shop is not taking messages right now.', statusCode: 409);
    }
    sent.add((conversationId, body, productId));
    final product = productId == null ? null : ChatProduct(id: productId, name: 'Product $productId', finalPrice: 3900);
    final m = _add(chat, body, fromMe: true, product: product, sender: 'Alex Morgan');
    _readUpTo[conversationId] = m.id;
    return m;
  }
}

/// Gives back [photo] (or throws [error]) instead of opening the gallery.
class FakePhotoPicker implements PhotoPicker {
  FakePhotoPicker({this.photo, this.error, this.hasCamera = false});

  PickedPhoto? photo;
  String? error;
  @override
  bool hasCamera;
  final List<bool> calls = [];

  /// A tiny JPEG header, enough for the upload.
  static final jpeg = PickedPhoto([0xff, 0xd8, 0xff, 0xe0, ...List.filled(20, 0)], 'image/jpeg');

  @override
  Future<PickedPhoto?> pick({bool camera = false}) async {
    calls.add(camera);
    if (error != null) throw PhotoException(error!);
    return photo;
  }
}

/// Records the links the app tried to open (directions, WhatsApp, calls).
class FakeLinks implements Links {
  final List<Uri> opened = [];
  bool works = true;

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return works;
  }
}

/// Roadside help for tests: requests are kept as API JSON and moved through
/// the same steps as the server. [shopSide] answers as a shop owner.
class FakeRoadsideApi implements RoadsideApi {
  FakeRoadsideApi({this.shopSide = false, List<RoadsideHelper>? helpers, List<Map<String, dynamic>>? requests})
      : helpers = helpers ?? [const RoadsideHelper(id: 1, name: 'Greenline Auto Care', fee: 500, distanceKm: 2.4, phone: '01811111111')],
        stored = [...?requests];

  final bool shopSide;
  List<RoadsideHelper> helpers;
  final List<Map<String, dynamic>> stored;
  GeoPoint? lastNear;
  RoadsideInput? lastInput;
  int _nextId = 50;

  static const shop = {
    'id': 1, 'name': 'Greenline Auto Care', 'area': 'Dhanmondi', 'business_phone': '01811111111',
    'whatsapp_number': '01811111111', 'latitude': 23.7465, 'longitude': 90.376, 'distance_km': 2.4,
  };

  /// An open request near the owner's branches, as a shop sees it.
  static Map<String, dynamic> openRequest(int id, {String problem = 'battery', String? note}) => {
    'id': id,
    'request_code': 'RSA-2026-${id.toString().padLeft(5, '0')}',
    'problem': problem,
    'latitude': 23.7937,
    'longitude': 90.4066,
    'location_note': note,
    'contact_phone': '01712345678',
    'vehicle': {'make': 'Toyota', 'model': 'Corolla', 'registration_number': 'DHAKA-METRO-GA-11-2233'},
    'customer': {'name': 'Rahim Uddin'},
    'status': 'open',
    'payment': {'status': 'unpaid'},
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'branches': [
      {'id': 1, 'name': 'Greenline Auto Care', 'distance_km': 5.8, 'fee': 500},
      {'id': 2, 'name': 'Greenline - Uttara', 'distance_km': 9.1, 'fee': 400},
    ],
    'history': <Map<String, dynamic>>[
      {'status': 'open', 'note': 'Battery dead: sent to 2 shops nearby', 'by': 'Rahim Uddin'},
    ],
  };

  static const _active = ['open', 'accepted', 'on_the_way', 'arrived'];
  static const _next = {'accepted': 'on_the_way', 'on_the_way': 'arrived', 'arrived': 'completed'};

  Map<String, dynamic> _actions(Map<String, dynamic> r) {
    final s = r['status'];
    final unpaid = (r['payment'] as Map)['status'] == 'unpaid';
    final billed = ((r['final_amount'] as num?) ?? 0) > 0;
    if (!shopSide) {
      return {
        'can_cancel': ['open', 'accepted', 'on_the_way'].contains(s),
        'can_pay': s == 'completed' && unpaid && billed,
      };
    }
    return {
      'can_accept': s == 'open',
      'can_decline': s == 'open',
      'next_status': _next[s],
      'can_release': ['accepted', 'on_the_way'].contains(s),
      'can_mark_cash': s == 'completed' && unpaid && billed,
    };
  }

  RoadsideRequest _out(Map<String, dynamic> r) {
    final json = {...r, 'actions': _actions(r)};
    if (shopSide && r['status'] == 'open') json['contact_phone'] = null;
    return RoadsideRequest.fromJson(json);
  }

  Map<String, dynamic> _find(int id) =>
      stored.firstWhere((r) => r['id'] == id, orElse: () => throw const ApiException('Request not found.', statusCode: 404));

  void _note(Map<String, dynamic> r, String note) =>
      (r['history'] as List).add({'status': r['status'], 'note': note, 'by': shopSide ? 'Greenline' : 'Alex Morgan'});

  @override
  Future<List<RoadsideHelper>> nearby(GeoPoint at) async {
    lastNear = at;
    return helpers;
  }

  @override
  Future<RoadsideList> list({bool done = false}) async {
    final shown = stored.where((r) => _active.contains(r['status']) != done).toList().reversed;
    return RoadsideList(
      requests: shown.map(_out).toList(),
      openCount: shopSide ? stored.where((r) => r['status'] == 'open').length : 0,
      activeCount: stored.where((r) => (shopSide ? _active.skip(1) : _active).contains(r['status'])).length,
    );
  }

  @override
  Future<RoadsideRequest> get(int id) async => _out(_find(id));

  @override
  Future<RoadsideRequest> create(RoadsideInput input) async {
    lastInput = input;
    if (helpers.isEmpty) throw const ApiException('No shop near you offers roadside help right now.', statusCode: 409);
    if (stored.any((r) => _active.contains(r['status']))) {
      throw const ApiException('You already have a request open.', statusCode: 409);
    }
    final id = _nextId++;
    final r = <String, dynamic>{
      'id': id,
      'request_code': 'RSA-2026-000$id',
      'problem': input.problem.apiValue,
      'description': input.description,
      'latitude': input.location.latitude,
      'longitude': input.location.longitude,
      'location_note': input.locationNote,
      'contact_phone': input.contactPhone,
      'customer': {'name': 'Alex Morgan'},
      'status': 'open',
      'payment': {'status': 'unpaid'},
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'open_since': DateTime.now().toUtc().toIso8601String(),
      'expires_at': DateTime.now().add(const Duration(minutes: 30)).toUtc().toIso8601String(),
      'history': <Map<String, dynamic>>[
        {'status': 'open', 'note': '${input.problem.label}: sent to ${helpers.length} shops nearby', 'by': 'Alex Morgan'},
      ],
    };
    stored.add(r);
    return _out(r);
  }

  /// Pretends the open request has waited [minutes] for a shop.
  void waited(int id, int minutes) {
    final since = DateTime.now().subtract(Duration(minutes: minutes));
    _find(id)
      ..['open_since'] = since.toUtc().toIso8601String()
      ..['expires_at'] = since.add(const Duration(minutes: 30)).toUtc().toIso8601String();
  }

  /// No shop accepted in time: the server closes the request.
  void expire(int id) {
    final r = _find(id);
    r['status'] = 'cancelled';
    r['cancel_reason'] = 'No shop accepted in time';
    r['expired'] = true;
    r['open_since'] = null;
    r['expires_at'] = null;
    (r['history'] as List).add({'status': 'cancelled', 'note': 'No shop accepted within 30 minutes, so the request was closed.'});
  }

  /// The shop accepting (customer-side tests call this to move a request on).
  void shopAccepts(int id, {int eta = 20}) {
    final r = _find(id);
    r['status'] = 'accepted';
    r['garage'] = shop;
    r['eta_minutes'] = eta;
    r['callout_fee'] = 500;
    r['accepted_at'] = DateTime.now().toUtc().toIso8601String();
    (r['history'] as List).add({'status': 'accepted', 'note': 'Greenline Auto Care accepted: about $eta min away'});
  }

  /// The shop moving a request on (customer-side tests).
  void shopSets(int id, String status, {double? amount}) {
    final r = _find(id);
    r['status'] = status;
    if (amount != null) r['final_amount'] = amount;
  }

  @override
  Future<RoadsideRequest> accept(int id, {int? garageId, required int etaMinutes}) async {
    final r = _find(id);
    if (r['status'] != 'open') throw const ApiException('Another shop has already taken this request.', statusCode: 409);
    final branch = (r['branches'] as List).cast<Map<String, dynamic>>().firstWhere((b) => b['id'] == (garageId ?? 1));
    r['status'] = 'accepted';
    r['garage'] = {...shop, 'id': branch['id'], 'name': branch['name']};
    r['eta_minutes'] = etaMinutes;
    r['callout_fee'] = branch['fee'];
    r['branches'] = <Map<String, dynamic>>[];
    _note(r, '${branch['name']} accepted: about $etaMinutes min away');
    return _out(r);
  }

  @override
  Future<void> decline(int id) async => stored.remove(_find(id));

  @override
  Future<RoadsideRequest> setStatus(int id, RoadsideStatus status,
      {String? reason, double? amount, String? workNote, bool cashReceived = false}) async {
    final r = _find(id);
    if (status == RoadsideStatus.cancelled) {
      r['status'] = 'cancelled';
      r['cancel_reason'] = reason;
      _note(r, 'Cancelled by the customer');
    } else if (status == RoadsideStatus.completed) {
      r['status'] = 'completed';
      r['final_amount'] = amount;
      r['work_note'] = workNote;
      if (cashReceived) r['payment'] = {'status': 'paid', 'method': 'cash'};
      _note(r, 'Done. Charged ৳${amount!.toStringAsFixed(0)}${cashReceived ? ', paid in cash' : ''}');
    } else {
      r['status'] = status.apiValue;
      _note(r, status.label);
    }
    return _out(r);
  }

  @override
  Future<void> release(int id, String reason) async {
    final r = _find(id);
    stored.remove(r); // the owner who dropped it does not see it again
  }

  @override
  Future<RoadsideRequest> cashReceived(int id) async {
    final r = _find(id);
    r['payment'] = {'status': 'paid', 'method': 'cash'};
    _note(r, 'Cash received');
    return _out(r);
  }

  @override
  Future<RoadsideRequest> pay(int id, OnlinePayVia via, {bool simulateFailure = false}) async {
    final r = _find(id);
    if (simulateFailure) throw const ApiException('The payment was declined (sandbox). Nothing was charged; try again.', statusCode: 402);
    r['payment'] = {'status': 'paid', 'method': 'online_sandbox', 'paid_via': via.apiValue, 'reference': 'SBX-TEST01'};
    _note(r, 'Paid online (sandbox, SBX-TEST01)');
    return _out(r);
  }
}

