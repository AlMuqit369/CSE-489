import '../models/booking.dart';
import '../models/invoice.dart';
import '../models/quotation.dart';
import '../models/review.dart';
import 'api_client.dart';

/// Booking endpoints. Tests swap in a fake implementation.
abstract class BookingApi {
  Future<List<TimeSlot>> availability({required int garageId, required int serviceId, required DateTime date});
  Future<Booking> create(BookingRequest request);
  Future<List<Booking>> list();
  Future<Booking> details(int id);
  Future<Booking> changeStatus(int id, BookingStatus status, {String? note});

  /// Garage owner: creates or replaces the inspection report.
  Future<Booking> saveInspection(int bookingId, Inspection inspection);

  /// Garage owner: sends a new quotation version.
  Future<Booking> sendQuotation(int bookingId, QuotationDraft draft);

  /// Customer: approves, asks for changes to, or declines a quotation.
  Future<Booking> respondToQuotation(int bookingId, int quotationId, QuotationAnswer answer, {String? note});

  /// Garage owner: gives the job to one of their mechanics (or moves it to another).
  Future<Booking> assignMechanic(int bookingId, int mechanicId, {String? note});

  /// Mechanic: accepts or declines a job. Returns null after declining
  /// (the job is no longer theirs to see).
  Future<Booking?> respondToAssignment(int bookingId, {required bool accept, String? note});

  /// Garage owner or the working mechanic: posts a progress note.
  Future<Booking> postRepairUpdate(int bookingId, String message, {int? progressPercent});

  /// Garage owner: issues the final invoice once the work is completed.
  Future<Booking> issueInvoice(int bookingId, InvoiceInput input);

  /// Garage owner: voids an invoice nothing has been paid on.
  Future<Booking> voidInvoice(int bookingId, String reason);

  /// Garage owner: records money received at the garage.
  Future<Booking> recordPayment(int bookingId, PaymentInput input);

  /// Customer: pays the balance through the SANDBOX gateway (test mode, no
  /// money moves). With [simulateFailure] the gateway declines; the failed
  /// attempt is kept on the invoice.
  Future<Booking> payOnline(int bookingId, PaymentMethod method, {bool simulateFailure = false});

  /// Customer: rates the garage once the car is delivered.
  Future<Booking> submitReview(int bookingId, ReviewInput input);

  /// Customer: changes their review (within 30 days).
  Future<Booking> editReview(int bookingId, ReviewInput input);

  /// Garage owner: replies to the review, or replaces the reply.
  Future<Booking> replyToReview(int bookingId, String reply);

  /// Garage owner or the mechanic on the job: takes parts from stock for it.
  Future<Booking> useParts(int bookingId, int partId, double quantity, {String? note});

  /// Puts unused parts taken for the job back in stock.
  Future<Booking> returnParts(int bookingId, int partId, double quantity, {String? note});
}

class HttpBookingApi implements BookingApi {
  HttpBookingApi(this._client);

  final ApiClient _client;

  Booking _booking(Map<String, dynamic> data) => Booking.fromJson(data['booking'] as Map<String, dynamic>);

  @override
  Future<List<TimeSlot>> availability({
    required int garageId,
    required int serviceId,
    required DateTime date,
  }) async {
    final data = await _client.get('/bookings/availability', query: {
      'garage_id': '$garageId',
      'service_id': '$serviceId',
      'date': ymd(date),
    });
    return (data['slots'] as List).map((s) => TimeSlot.fromJson(s as Map<String, dynamic>)).toList();
  }

  @override
  Future<Booking> create(BookingRequest request) async =>
      _booking(await _client.post('/bookings', request.toJson()));

  @override
  Future<List<Booking>> list() async {
    final data = await _client.get('/bookings');
    return (data['bookings'] as List).map((b) => Booking.fromJson(b as Map<String, dynamic>)).toList();
  }

  @override
  Future<Booking> details(int id) async => _booking(await _client.get('/bookings/$id'));

  @override
  Future<Booking> changeStatus(int id, BookingStatus status, {String? note}) async => _booking(
        await _client.post('/bookings/$id/status', {'status': status.apiValue, 'note': note ?? ''}),
      );

  @override
  Future<Booking> saveInspection(int bookingId, Inspection inspection) async =>
      _booking(await _client.put('/bookings/$bookingId/inspection', inspection.toJson()));

  @override
  Future<Booking> sendQuotation(int bookingId, QuotationDraft draft) async =>
      _booking(await _client.post('/bookings/$bookingId/quotations', draft.toJson()));

  @override
  Future<Booking> respondToQuotation(int bookingId, int quotationId, QuotationAnswer answer, {String? note}) async =>
      _booking(await _client.post(
        '/bookings/$bookingId/quotations/$quotationId/respond',
        {'action': answer.apiValue, 'note': note ?? ''},
      ));

  @override
  Future<Booking> assignMechanic(int bookingId, int mechanicId, {String? note}) async => _booking(
      await _client.post('/bookings/$bookingId/assignment', {'mechanic_user_id': mechanicId, 'note': note ?? ''}));

  @override
  Future<Booking?> respondToAssignment(int bookingId, {required bool accept, String? note}) async {
    final data = await _client.post('/bookings/$bookingId/assignment/respond', {
      'action': accept ? 'accept' : 'decline',
      'note': note ?? '',
    });
    return data['booking'] == null ? null : _booking(data);
  }

  @override
  Future<Booking> issueInvoice(int bookingId, InvoiceInput input) async =>
      _booking(await _client.post('/bookings/$bookingId/invoice', input.toJson()));

  @override
  Future<Booking> voidInvoice(int bookingId, String reason) async =>
      _booking(await _client.post('/bookings/$bookingId/invoice/void', {'reason': reason}));

  @override
  Future<Booking> recordPayment(int bookingId, PaymentInput input) async =>
      _booking(await _client.post('/bookings/$bookingId/payments', input.toJson()));

  @override
  Future<Booking> payOnline(int bookingId, PaymentMethod method, {bool simulateFailure = false}) async =>
      _booking(await _client.post('/bookings/$bookingId/invoice/pay', {
        'method': method.apiValue,
        'simulate': simulateFailure ? 'failure' : 'success',
      }));

  @override
  Future<Booking> submitReview(int bookingId, ReviewInput input) async =>
      _booking(await _client.post('/bookings/$bookingId/review', input.toJson()));

  @override
  Future<Booking> editReview(int bookingId, ReviewInput input) async =>
      _booking(await _client.put('/bookings/$bookingId/review', input.toJson()));

  @override
  Future<Booking> replyToReview(int bookingId, String reply) async =>
      _booking(await _client.put('/bookings/$bookingId/review/reply', {'reply': reply.trim()}));

  @override
  Future<Booking> postRepairUpdate(int bookingId, String message, {int? progressPercent}) async => _booking(
      await _client.post('/bookings/$bookingId/updates', {'message': message, 'progress_percent': progressPercent}));

  @override
  Future<Booking> useParts(int bookingId, int partId, double quantity, {String? note}) async => _booking(
      await _client.post('/bookings/$bookingId/parts', {'part_id': partId, 'quantity': quantity, 'note': note ?? ''}));

  @override
  Future<Booking> returnParts(int bookingId, int partId, double quantity, {String? note}) async => _booking(await _client
      .post('/bookings/$bookingId/parts/return', {'part_id': partId, 'quantity': quantity, 'note': note ?? ''}));
}
