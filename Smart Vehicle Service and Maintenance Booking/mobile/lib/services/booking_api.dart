import '../models/booking.dart';
import 'api_client.dart';

/// Booking endpoints. Tests swap in a fake implementation.
abstract class BookingApi {
  Future<List<TimeSlot>> availability({required int garageId, required int serviceId, required DateTime date});
  Future<Booking> create(BookingRequest request);
  Future<List<Booking>> list();
  Future<Booking> details(int id);
  Future<Booking> changeStatus(int id, BookingStatus status, {String? note});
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
}
