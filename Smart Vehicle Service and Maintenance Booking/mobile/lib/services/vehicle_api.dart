import '../models/maintenance.dart';
import '../models/vehicle.dart';
import 'api_client.dart';

/// A reminder marked done, the next one if it repeats, and the vehicle (its
/// mileage and summary may have changed).
class ReminderDone {
  const ReminderDone({required this.reminder, required this.vehicle, this.next});

  final Reminder reminder;
  final Reminder? next;
  final Vehicle vehicle;
}

/// My Vehicles endpoints, with service history and maintenance reminders.
/// Tests swap in a fake implementation.
abstract class VehicleApi {
  Future<List<Vehicle>> list();
  Future<Vehicle> create(VehicleInput input);
  Future<Vehicle> update(int id, VehicleInput input);
  Future<void> delete(int id);

  /// Sets the odometer reading (it can only go up).
  Future<Vehicle> updateMileage(int vehicleId, int km);

  /// Newest first.
  Future<List<ServiceRecord>> history(int vehicleId);
  Future<(ServiceRecord, Vehicle)> addRecord(int vehicleId, ServiceRecordInput input);
  Future<(ServiceRecord, Vehicle)> updateRecord(int vehicleId, int recordId, ServiceRecordInput input);
  Future<void> deleteRecord(int vehicleId, int recordId);

  Future<ReminderList> reminders(int vehicleId);
  Future<Reminder> addReminder(int vehicleId, ReminderInput input);
  Future<Reminder> updateReminder(int vehicleId, int reminderId, ReminderInput input);
  Future<void> deleteReminder(int vehicleId, int reminderId);

  /// [odometerKm]: the reading when it was done. [addToHistory] also logs it
  /// as a service done today.
  Future<ReminderDone> completeReminder(int vehicleId, int reminderId, {int? odometerKm, bool addToHistory = false});
}

class HttpVehicleApi implements VehicleApi {
  HttpVehicleApi(this._client);

  final ApiClient _client;

  @override
  Future<List<Vehicle>> list() async {
    final data = await _client.get('/vehicles');
    return (data['vehicles'] as List)
        .map((v) => Vehicle.fromJson(v as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Vehicle> create(VehicleInput input) async {
    final data = await _client.post('/vehicles', input.toJson());
    return Vehicle.fromJson(data['vehicle'] as Map<String, dynamic>);
  }

  @override
  Future<Vehicle> update(int id, VehicleInput input) async {
    final data = await _client.put('/vehicles/$id', input.toJson());
    return Vehicle.fromJson(data['vehicle'] as Map<String, dynamic>);
  }

  @override
  Future<void> delete(int id) => _client.delete('/vehicles/$id');

  Vehicle _vehicle(Map<String, dynamic> data) => Vehicle.fromJson(data['vehicle'] as Map<String, dynamic>);

  (ServiceRecord, Vehicle) _record(Map<String, dynamic> data) =>
      (ServiceRecord.fromJson(data['entry'] as Map<String, dynamic>), _vehicle(data));

  @override
  Future<Vehicle> updateMileage(int vehicleId, int km) async =>
      _vehicle(await _client.patch('/vehicles/$vehicleId/mileage', {'mileage_km': km}));

  @override
  Future<List<ServiceRecord>> history(int vehicleId) async {
    final data = await _client.get('/vehicles/$vehicleId/history');
    return (data['history'] as List).map((h) => ServiceRecord.fromJson(h as Map<String, dynamic>)).toList();
  }

  @override
  Future<(ServiceRecord, Vehicle)> addRecord(int vehicleId, ServiceRecordInput input) async =>
      _record(await _client.post('/vehicles/$vehicleId/history', input.toJson()));

  @override
  Future<(ServiceRecord, Vehicle)> updateRecord(int vehicleId, int recordId, ServiceRecordInput input) async =>
      _record(await _client.put('/vehicles/$vehicleId/history/$recordId', input.toJson()));

  @override
  Future<void> deleteRecord(int vehicleId, int recordId) => _client.delete('/vehicles/$vehicleId/history/$recordId');

  @override
  Future<ReminderList> reminders(int vehicleId) async =>
      ReminderList.fromJson(await _client.get('/vehicles/$vehicleId/reminders'));

  @override
  Future<Reminder> addReminder(int vehicleId, ReminderInput input) async => Reminder.fromJson(
    (await _client.post('/vehicles/$vehicleId/reminders', input.toJson()))['reminder'] as Map<String, dynamic>,
  );

  @override
  Future<Reminder> updateReminder(int vehicleId, int reminderId, ReminderInput input) async => Reminder.fromJson(
    (await _client.put('/vehicles/$vehicleId/reminders/$reminderId', input.toJson()))['reminder']
        as Map<String, dynamic>,
  );

  @override
  Future<void> deleteReminder(int vehicleId, int reminderId) =>
      _client.delete('/vehicles/$vehicleId/reminders/$reminderId');

  @override
  Future<ReminderDone> completeReminder(int vehicleId, int reminderId, {int? odometerKm, bool addToHistory = false}) async {
    final data = await _client.post('/vehicles/$vehicleId/reminders/$reminderId/complete', {
      'odometer_km': odometerKm,
      'add_to_history': addToHistory,
    });
    return ReminderDone(
      reminder: Reminder.fromJson(data['reminder'] as Map<String, dynamic>),
      next: data['next_reminder'] == null ? null : Reminder.fromJson(data['next_reminder'] as Map<String, dynamic>),
      vehicle: _vehicle(data),
    );
  }
}
