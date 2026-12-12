import '../models/admin.dart';
import '../models/app_user.dart';
import '../models/garage.dart';
import '../models/service_request.dart';
import 'api_client.dart';

/// Admin endpoints (backend/src/routes/admin.js). Tests swap in a fake.
abstract class AdminApi {
  Future<AdminOverview> overview();
  Future<List<AuditEntry>> auditLog({String? targetType});

  Future<List<AdminGarage>> garages({GarageStatus? status, String search = ''});
  Future<AdminGarage> garage(int id);

  /// [note] is required for rejected and suspended.
  Future<AdminGarage> setGarageStatus(int id, GarageStatus status, {String? note});

  Future<List<AdminUser>> users({UserRole? role, bool? active, String search = ''});

  /// [note] is required when deactivating.
  Future<AdminUser> setUserActive(int id, bool active, {String? note});

  Future<List<AdminService>> services();
  Future<AdminService> createService(ServiceInput input);
  Future<AdminService> updateService(int id, ServiceInput input);

  /// New services shops asked for ([status] pending: oldest first), and how many are pending.
  Future<(List<ServiceRequest>, int)> serviceRequests({ServiceRequestStatus status = ServiceRequestStatus.pending});
  Future<ServiceRequest> approveServiceRequest(int id, ServiceApproval approval);

  /// [note] is shown to the shop.
  Future<ServiceRequest> rejectServiceRequest(int id, String note);
}

class HttpAdminApi implements AdminApi {
  HttpAdminApi(this._client);

  final ApiClient _client;

  @override
  Future<AdminOverview> overview() async => AdminOverview.fromJson(await _client.get('/admin/overview'));

  @override
  Future<List<AuditEntry>> auditLog({String? targetType}) async {
    final data = await _client.get('/admin/audit-logs', query: {'target_type': targetType ?? ''});
    return (data['entries'] as List).map((e) => AuditEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<List<AdminGarage>> garages({GarageStatus? status, String search = ''}) async {
    final data = await _client.get('/admin/garages', query: {
      'status': status?.apiValue ?? '',
      'search': search.trim(),
    });
    return (data['garages'] as List).map((g) => AdminGarage.fromJson(g as Map<String, dynamic>)).toList();
  }

  @override
  Future<AdminGarage> garage(int id) async =>
      AdminGarage.fromJson((await _client.get('/admin/garages/$id'))['garage'] as Map<String, dynamic>);

  @override
  Future<AdminGarage> setGarageStatus(int id, GarageStatus status, {String? note}) async {
    final data = await _client.post('/admin/garages/$id/status', {
      'status': status.apiValue,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
    return AdminGarage.fromJson(data['garage'] as Map<String, dynamic>);
  }

  @override
  Future<List<AdminUser>> users({UserRole? role, bool? active, String search = ''}) async {
    final data = await _client.get('/admin/users', query: {
      'role': role?.apiValue ?? '',
      'status': active == null ? '' : (active ? 'active' : 'inactive'),
      'search': search.trim(),
    });
    return (data['users'] as List).map((u) => AdminUser.fromJson(u as Map<String, dynamic>)).toList();
  }

  @override
  Future<AdminUser> setUserActive(int id, bool active, {String? note}) async {
    final data = await _client.post('/admin/users/$id/active', {
      'is_active': active,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
    return AdminUser.fromJson(data['user'] as Map<String, dynamic>);
  }

  @override
  Future<List<AdminService>> services() async {
    final data = await _client.get('/admin/services');
    return (data['services'] as List).map((s) => AdminService.fromJson(s as Map<String, dynamic>)).toList();
  }

  @override
  Future<AdminService> createService(ServiceInput input) async => AdminService.fromJson(
      (await _client.post('/admin/services', input.toJson()))['service'] as Map<String, dynamic>);

  @override
  Future<AdminService> updateService(int id, ServiceInput input) async => AdminService.fromJson(
      (await _client.put('/admin/services/$id', input.toJson()))['service'] as Map<String, dynamic>);

  @override
  Future<(List<ServiceRequest>, int)> serviceRequests({ServiceRequestStatus status = ServiceRequestStatus.pending}) async {
    final data = await _client.get('/admin/service-requests', query: {'status': status.apiValue});
    return (
      (data['requests'] as List).map((r) => ServiceRequest.fromJson(r as Map<String, dynamic>)).toList(),
      (data['pending'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<ServiceRequest> approveServiceRequest(int id, ServiceApproval approval) async => ServiceRequest.fromJson(
      (await _client.post('/admin/service-requests/$id/approve', approval.toJson()))['request'] as Map<String, dynamic>);

  @override
  Future<ServiceRequest> rejectServiceRequest(int id, String note) async => ServiceRequest.fromJson(
      (await _client.post('/admin/service-requests/$id/reject', {'note': note.trim()}))['request'] as Map<String, dynamic>);
}
