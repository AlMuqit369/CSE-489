import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/booking.dart';
import '../models/invoice.dart';
import '../models/mechanic.dart';
import '../models/quotation.dart';
import '../models/review.dart';
import '../services/api_client.dart';
import '../services/booking_api.dart';

/// The signed-in user's bookings (customer: their own; garage owner: their garage's).
class BookingsController extends ChangeNotifier {
  BookingsController(this._api);

  final BookingApi _api;

  List<Booking> _bookings = const [];
  bool _loading = false;
  bool _loaded = false;
  String? _error;
  int? _userId;

  List<Booking> get all => _bookings;
  bool get isLoading => _loading;
  bool get hasLoaded => _loaded;
  String? get error => _error;

  /// Waiting for the garage to accept or reject.
  List<Booking> get pending => _sorted(_bookings.where((b) => b.status == BookingStatus.pending), upcomingFirst: true);

  /// Still on the schedule (includes pending).
  List<Booking> get active => _sorted(_bookings.where((b) => b.status.isActive), upcomingFirst: true);

  /// Active but already accepted (for the garage owner's "Upcoming" list).
  List<Booking> get accepted =>
      _sorted(_bookings.where((b) => b.status.isActive && b.status != BookingStatus.pending), upcomingFirst: true);

  /// Mechanic: jobs given to them that they haven't accepted or declined yet.
  List<Booking> get newJobs => _sorted(
      _bookings.where((b) => b.status.isActive && b.mechanic?.status == AssignmentStatus.assigned),
      upcomingFirst: true);

  /// Mechanic: jobs they accepted and haven't finished.
  List<Booking> get workingJobs => _sorted(
      _bookings.where((b) => b.status.isActive && b.mechanic?.status == AssignmentStatus.accepted),
      upcomingFirst: true);

  /// Mechanic: jobs whose work they completed, or that were closed.
  List<Booking> get doneJobs => _sorted(
      _bookings.where((b) => !b.status.isActive || b.mechanic?.status == AssignmentStatus.completed),
      upcomingFirst: false);

  /// Finished, rejected or cancelled.
  List<Booking> get history => _sorted(_bookings.where((b) => !b.status.isActive), upcomingFirst: false);

  /// The customer's next active booking, for the Home tab.
  Booking? get next => active.isEmpty ? null : active.first;

  List<Booking> _sorted(Iterable<Booking> items, {required bool upcomingFirst}) {
    final list = items.toList()
      ..sort((a, b) => upcomingFirst ? a.start.compareTo(b.start) : b.start.compareTo(a.start));
    return list;
  }

  void bindUser(AppUser? user) {
    if (user?.id == _userId) return;
    _userId = user?.id;
    _bookings = const [];
    _loaded = false;
    _error = null;
    if (user != null && user.role != UserRole.admin) {
      load();
    } else {
      notifyListeners();
    }
  }

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _bookings = await _api.list();
      _loaded = true;
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void _upsert(Booking booking) {
    final exists = _bookings.any((b) => b.id == booking.id);
    _bookings = exists
        ? [for (final b in _bookings) b.id == booking.id ? booking : b]
        : [booking, ..._bookings];
    notifyListeners();
  }

  /// Throws [ApiException] (e.g. slot just became full).
  Future<Booking> create(BookingRequest request) async {
    final booking = await _api.create(request);
    _upsert(booking);
    return booking;
  }

  /// Throws [ApiException].
  Future<Booking> changeStatus(int id, BookingStatus status, {String? note}) async {
    final booking = await _api.changeStatus(id, status, note: note);
    _upsert(booking);
    return booking;
  }

  /// Throws [ApiException].
  Future<Booking> saveInspection(int id, Inspection inspection) async {
    final booking = await _api.saveInspection(id, inspection);
    _upsert(booking);
    return booking;
  }

  /// Throws [ApiException].
  Future<Booking> sendQuotation(int id, QuotationDraft draft) async {
    final booking = await _api.sendQuotation(id, draft);
    _upsert(booking);
    return booking;
  }

  /// Throws [ApiException].
  Future<Booking> respondToQuotation(int id, int quotationId, QuotationAnswer answer, {String? note}) async {
    final booking = await _api.respondToQuotation(id, quotationId, answer, note: note);
    _upsert(booking);
    return booking;
  }

  /// Throws [ApiException].
  Future<Booking> assignMechanic(int id, int mechanicId, {String? note}) async {
    final booking = await _api.assignMechanic(id, mechanicId, note: note);
    _upsert(booking);
    return booking;
  }

  /// Returns null after declining; the job then leaves the list. Throws [ApiException].
  Future<Booking?> respondToAssignment(int id, {required bool accept, String? note}) async {
    final booking = await _api.respondToAssignment(id, accept: accept, note: note);
    if (booking == null) {
      _bookings = [for (final b in _bookings) if (b.id != id) b];
      notifyListeners();
    } else {
      _upsert(booking);
    }
    return booking;
  }

  /// Throws [ApiException].
  Future<Booking> postRepairUpdate(int id, String message, {int? progressPercent}) async {
    final booking = await _api.postRepairUpdate(id, message, progressPercent: progressPercent);
    _upsert(booking);
    return booking;
  }

  /// Throws [ApiException].
  Future<Booking> issueInvoice(int id, InvoiceInput input) async => _keep(await _api.issueInvoice(id, input));

  /// Throws [ApiException].
  Future<Booking> voidInvoice(int id, String reason) async => _keep(await _api.voidInvoice(id, reason));

  /// Throws [ApiException].
  Future<Booking> recordPayment(int id, PaymentInput input) async => _keep(await _api.recordPayment(id, input));

  /// Throws [ApiException].
  Future<Booking> payOnline(int id, PaymentMethod method, {bool simulateFailure = false}) async =>
      _keep(await _api.payOnline(id, method, simulateFailure: simulateFailure));

  /// Throws [ApiException].
  Future<Booking> submitReview(int id, ReviewInput input) async => _keep(await _api.submitReview(id, input));

  /// Throws [ApiException].
  Future<Booking> editReview(int id, ReviewInput input) async => _keep(await _api.editReview(id, input));

  /// Throws [ApiException].
  Future<Booking> replyToReview(int id, String reply) async => _keep(await _api.replyToReview(id, reply));

  /// Throws [ApiException].
  Future<Booking> useParts(int id, int partId, double quantity, {String? note}) async =>
      _keep(await _api.useParts(id, partId, quantity, note: note));

  /// Throws [ApiException].
  Future<Booking> returnParts(int id, int partId, double quantity, {String? note}) async =>
      _keep(await _api.returnParts(id, partId, quantity, note: note));

  Booking _keep(Booking b) {
    _upsert(b);
    return b;
  }

  /// Loads full details (with history) and keeps the list in sync.
  Future<Booking> refreshOne(int id) async {
    final booking = await _api.details(id);
    _upsert(booking);
    return booking;
  }
}
