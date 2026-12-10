import '../models/booking.dart';
import '../models/quotation.dart';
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
}
