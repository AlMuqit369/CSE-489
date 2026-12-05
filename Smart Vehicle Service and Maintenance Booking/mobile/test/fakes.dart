import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/services/booking_api.dart';
import 'package:smart_vehicle_service/models/vehicle.dart';
import 'package:smart_vehicle_service/services/api_client.dart';
import 'package:smart_vehicle_service/services/garage_api.dart';
import 'package:smart_vehicle_service/services/vehicle_api.dart';

/// In-memory stand-in for /api/vehicles.
class FakeVehicleApi implements VehicleApi {
  final List<Vehicle> vehicles = [];
  int _nextId = 1;

  Vehicle _build(int id, VehicleInput i) => Vehicle(
        id: id,
        registrationNumber: i.registrationNumber.trim().toUpperCase(),
        make: i.make.trim(),
        model: i.model.trim(),
        type: i.type,
        modelYear: i.modelYear,
        mileageKm: i.mileageKm,
      );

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
  Future<List<Vehicle>> list() async => List.of(vehicles.reversed);

  @override
  Future<Vehicle> create(VehicleInput input) async {
    _checkDuplicate(input);
    final v = _build(_nextId++, input);
    vehicles.add(v);
    return v;
  }

  @override
  Future<Vehicle> update(int id, VehicleInput input) async {
    _checkDuplicate(input, exceptId: id);
    final v = _build(id, input);
    vehicles[vehicles.indexWhere((x) => x.id == id)] = v;
    return v;
  }

  @override
  Future<void> delete(int id) async => vehicles.removeWhere((v) => v.id == id);
}

/// In-memory stand-in for /api/garages and /api/services.
class FakeGarageApi implements GarageApi {
  FakeGarageApi({this.mine, List<Garage>? others}) : others = others ?? [];

  Garage? mine;
  final List<Garage> others;

  static const catalogue = [
    ServiceCategory(id: 1, name: 'Oil & filter change'),
    ServiceCategory(id: 2, name: 'Brake service'),
    ServiceCategory(id: 3, name: 'Car wash'),
  ];

  @override
  Future<List<ServiceCategory>> serviceCatalogue() async => catalogue;

  @override
  Future<Garage?> myGarage() async => mine;

  @override
  Future<Garage> saveMyGarage(GarageProfileInput i) async {
    return mine = Garage(
      id: 99,
      name: i.name.trim(),
      businessPhone: i.businessPhone.trim(),
      address: i.address.trim(),
      area: (i.area ?? '').trim().isEmpty ? null : i.area!.trim(),
      status: GarageStatus.pending,
      services: mine?.services ?? const [],
    );
  }

  @override
  Future<Garage> saveMyServices(List<OfferedService> services) async {
    final g = mine!;
    return mine = Garage(
      id: g.id,
      name: g.name,
      businessPhone: g.businessPhone,
      address: g.address,
      area: g.area,
      status: g.status,
      services: services,
    );
  }

  @override
  Future<List<Garage>> search({String query = '', int? serviceId}) async {
    final q = query.trim().toLowerCase();
    return others
        .where((g) => q.isEmpty || g.name.toLowerCase().contains(q) || (g.area ?? '').toLowerCase().contains(q))
        .where((g) => serviceId == null || g.services.any((s) => s.serviceId == serviceId))
        .toList();
  }

  @override
  Future<Garage> details(int id) async => others.firstWhere((g) => g.id == id);
}

/// In-memory stand-in for /api/bookings. [role] decides which status
/// changes are allowed, like the real API.
class FakeBookingApi implements BookingApi {
  FakeBookingApi({this.role = 'customer', this.garages = const [], FakeVehicleApi? vehicles, List<Booking>? bookings})
      : vehicles = vehicles ?? FakeVehicleApi(),
        bookings = bookings ?? [];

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
      BookingStatus.confirmed: [BookingStatus.inProgress, BookingStatus.cancelled],
      BookingStatus.inProgress: [BookingStatus.completed],
    },
  };

  static Booking sample({
    int id = 1,
    BookingStatus status = BookingStatus.pending,
    List<BookingStatus> next = const [],
    DateTime? start,
  }) {
    final s = start ?? DateTime.now().add(const Duration(days: 2));
    return Booking(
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
      customerName: 'Alex Morgan',
      customerPhone: '01712345678',
      nextStatuses: next,
      history: [BookingHistoryEntry(newStatus: BookingStatus.pending, changedAt: DateTime(2026, 12, 1, 9))],
    );
  }

  Booking _with(Booking b, BookingStatus status, List<BookingHistoryEntry> history) => Booking(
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
        customerName: b.customerName,
        customerPhone: b.customerPhone,
        issueDescription: b.issueDescription,
        nextStatuses: _transitions[role]![status] ?? const [],
        history: history,
      );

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
    if (!(_transitions[role]![b.status] ?? const []).contains(status)) {
      throw const ApiException("This booking can't be changed right now.", statusCode: 409);
    }
    final updated = _with(b, status, [
      ...b.history,
      BookingHistoryEntry(oldStatus: b.status, newStatus: status, note: note, changedAt: DateTime.now()),
    ]);
    bookings[i] = updated;
    return updated;
  }
}
