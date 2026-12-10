import 'package:smart_vehicle_service/models/admin.dart';
import 'package:smart_vehicle_service/models/app_user.dart';
import 'package:smart_vehicle_service/models/booking.dart';
import 'package:smart_vehicle_service/models/garage.dart';
import 'package:smart_vehicle_service/models/invoice.dart';
import 'package:smart_vehicle_service/models/mechanic.dart';
import 'package:smart_vehicle_service/models/quotation.dart';
import 'package:smart_vehicle_service/models/review.dart';
import 'package:smart_vehicle_service/services/admin_api.dart';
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
  }) : vehicles = vehicles ?? FakeVehicleApi(),
       bookings = bookings ?? [];

  /// When set, replies to reviews also show up in its review list (by booking id).
  final FakeGarageApi? garageApi;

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
        review: review);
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
  }) {
    final updates = repairUpdates ?? b.repairUpdates;
    final withPercent = updates.where((u) => u.progressPercent != null);
    return _rebuild(b, role, status, history, inspection ?? b.inspection, quotations ?? b.quotations,
        mechanic: identical(mechanic, _keep) ? b.mechanic : mechanic as BookingMechanic?,
        repairUpdates: updates,
        progressPercent: withPercent.isEmpty ? null : withPercent.first.progressPercent,
        invoice: identical(invoice, _keep) ? b.invoice : invoice as Invoice?,
        review: identical(review, _keep) ? b.review : review as Review?);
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
    );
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
  FakeAdminApi({List<AdminGarage>? garages, List<AdminUser>? users, List<AdminService>? services})
      : garageList = [...?garages],
        userList = [...?users],
        serviceList = [...?services];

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
