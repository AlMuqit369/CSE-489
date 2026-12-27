import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/admin.dart';
import '../../models/service_request.dart';
import '../../services/admin_api.dart';
import '../../services/api_client.dart';
import '../../state/admin_changes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../garage_owner/service_request_widgets.dart' show serviceRequestTerms;
import 'admin_widgets.dart';
import '../../widgets/glass.dart';

/// Admin tab: new services shops asked for (approve or reject) and the
/// service catalogue garages pick from.
class AdminServicesScreen extends StatefulWidget {
  const AdminServicesScreen({super.key});

  @override
  State<AdminServicesScreen> createState() => _AdminServicesScreenState();
}

class _AdminServicesScreenState extends State<AdminServicesScreen> {
  List<AdminService> _services = const [];
  List<ServiceRequest> _requests = const [];
  final Set<int> _busy = {};
  bool _loading = true;
  String? _error;
  late final AdminChanges _changes;

  @override
  void initState() {
    super.initState();
    _changes = context.read<AdminChanges>()..addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<AdminApi>();
      final results = await Future.wait([api.services(), api.serviceRequests()]);
      if (!mounted) return;
      setState(() {
        _services = results[0] as List<AdminService>;
        _requests = (results[1] as (List<ServiceRequest>, int)).$1;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([AdminService? service]) async {
    final saved = await showGlassDialog<AdminService>(
      context: context,
      builder: (_) => ServiceFormDialog(service: service),
    );
    if (saved == null || !mounted) return;
    showSnack(context, service == null ? 'Service added' : 'Service saved');
    _changes.changed(); // reloads this list and the overview
  }

  Future<void> _approve(ServiceRequest r) async {
    final done = await showGlassDialog<ServiceRequest>(
      context: context,
      builder: (_) => ApproveServiceDialog(request: r, services: _services),
    );
    if (done == null || !mounted) return;
    showSnack(context, '"${done.serviceName}" approved; ${r.garageName} now offers it');
    _changes.changed();
  }

  Future<void> _reject(ServiceRequest r) async {
    final note = await askForReason(
      context,
      title: 'Reject "${r.name}"?',
      message: '${r.garageName} sees your reason.',
      confirmLabel: 'Reject',
      reasonLabel: 'Reason for the shop',
      reasonHint: 'e.g. Use "Car wash" instead',
    );
    if (note == null || !mounted) return;
    setState(() => _busy.add(-r.id));
    try {
      await context.read<AdminApi>().rejectServiceRequest(r.id, note);
      if (!mounted) return;
      showSnack(context, 'Request rejected');
      _changes.changed();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(-r.id));
    }
  }

  Widget _requestCard(ServiceRequest r) {
    final busy = _busy.contains(-r.id);
    return AppCard(
      key: Key('admin-request-${r.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          if ((r.description ?? '').isNotEmpty) Text(r.description!, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 4),
          Text(
            [
              r.garageName,
              if (r.garageArea != null) r.garageArea!,
              if (!r.garageVerified) 'shop not verified yet',
            ].join(' · '),
            style: const TextStyle(color: AppColors.primaryDark, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          Text(
            [serviceRequestTerms(r), if (r.createdAt != null) 'asked ${formatDate(r.createdAt!)}'].join(' · '),
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: Key('admin-request-${r.id}-reject'),
                onPressed: busy ? null : () => _reject(r),
                style: TextButton.styleFrom(foregroundColor: AppColors.error),
                child: const Text('Reject'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: Key('admin-request-${r.id}-approve'),
                onPressed: busy ? null : () => _approve(r),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                child: const Text('Approve'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _setActive(AdminService s, bool active) async {
    if (!active) {
      final ok = await askForReason(
        context,
        title: 'Hide "${s.name}"?',
        message: 'Customers won\'t see it and it can\'t be booked. '
            '${s.garageCount} garage${s.garageCount == 1 ? '' : 's'} offer it; they keep their price in case you enable it again.',
        confirmLabel: 'Hide',
        askReason: false,
      );
      if (ok == null || !mounted) return;
    }
    setState(() => _busy.add(s.id));
    try {
      await context.read<AdminApi>().updateService(
            s.id,
            ServiceInput(name: s.name, description: s.description, isActive: active),
          );
      if (!mounted) return;
      showSnack(context, active ? '"${s.name}" is visible again' : '"${s.name}" hidden');
      _changes.changed();
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(s.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Service catalogue')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('admin-add-service'),
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add service'),
      ),
      body: RefreshIndicator(onRefresh: _load, child: _list()),
    );
  }

  Widget _list() {
    if (_loading && _services.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return ListView(children: [
        EmptyState(icon: Icons.cloud_off_outlined, title: 'Could not load services', message: _error),
        Center(child: TextButton(onPressed: _load, child: const Text('Try again'))),
      ]);
    }
    if (_services.isEmpty) {
      return ListView(children: const [EmptyState(icon: Icons.build_outlined, title: 'No services yet')]);
    }
    final active = _services.where((s) => s.isActive).length;
    return ListView(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 96 + bottomInset(context)),
      children: [
        if (_requests.isNotEmpty) ...[
          Text(
            '${_requests.length} new service${_requests.length == 1 ? '' : 's'} requested by shops',
            key: const Key('admin-requests-heading'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          const Text(
            'Approve to add it to the catalogue (the shop then offers it at its price), or match it to a service you already have.',
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 10),
          for (final r in _requests) ...[_requestCard(r), const SizedBox(height: 10)],
          const SizedBox(height: 12),
          Text('Catalogue', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
        ],
        Text(
          '$active of ${_services.length} services visible to garages and customers',
          style: const TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 10),
        for (final s in _services) ...[
          AppCard(
            key: Key('admin-service-${s.id}'),
            onTap: () => _openForm(s),
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: s.isActive ? AppColors.primaryDark : AppColors.muted,
                        ),
                      ),
                      if (s.description != null && s.description!.isNotEmpty)
                        Text(s.description!, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                        [
                          'Offered by ${s.garageCount} garage${s.garageCount == 1 ? '' : 's'}',
                          if (!s.isActive) 'Hidden',
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12,
                          color: s.isActive ? AppColors.primary : AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_busy.contains(s.id))
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                else
                  Switch(
                    key: Key('admin-service-${s.id}-switch'),
                    value: s.isActive,
                    onChanged: (v) => _setActive(s, v),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// Add or edit a catalogue service. Pops with the saved [AdminService].
class ServiceFormDialog extends StatefulWidget {
  const ServiceFormDialog({super.key, this.service});

  final AdminService? service;

  @override
  State<ServiceFormDialog> createState() => _ServiceFormDialogState();
}

class _ServiceFormDialogState extends State<ServiceFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.service?.name);
  late final _description = TextEditingController(text: widget.service?.description);
  Map<String, String> _serverErrors = const {};
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _serverErrors = const {});
    if (!_formKey.currentState!.validate()) return;
    final input = ServiceInput(
      name: _name.text,
      description: _description.text,
      isActive: widget.service?.isActive ?? true,
    );
    setState(() => _saving = true);
    try {
      final api = context.read<AdminApi>();
      final saved = widget.service == null
          ? await api.createService(input)
          : await api.updateService(widget.service!.id, input);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      if (e.fieldErrors.isEmpty) showSnack(context, e.message);
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.service == null ? 'Add service' : 'Edit service'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const Key('service-name'),
              controller: _name,
              autofocus: widget.service == null,
              maxLength: 100,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Service name'),
              validator: (v) {
                final value = (v ?? '').trim();
                if (value.length < 2) return 'Enter the service name.';
                return _serverErrors['name'];
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: const Key('service-description'),
              controller: _description,
              maxLines: 2,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Description (optional)'),
              validator: (_) => _serverErrors['description'],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('service-save'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Save'),
        ),
      ],
    );
  }
}

/// Approves a shop's request, either as a new catalogue service (name and
/// description can be tidied) or as a service already in the catalogue.
/// Pops with the approved [ServiceRequest].
class ApproveServiceDialog extends StatefulWidget {
  const ApproveServiceDialog({super.key, required this.request, required this.services});

  final ServiceRequest request;
  final List<AdminService> services;

  @override
  State<ApproveServiceDialog> createState() => _ApproveServiceDialogState();
}

class _ApproveServiceDialogState extends State<ApproveServiceDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.request.name);
  late final _description = TextEditingController(text: widget.request.description);
  final _note = TextEditingController();
  bool _asNew = true;
  int? _existingId;
  Map<String, String> _serverErrors = const {};
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _serverErrors = const {});
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final approval = _asNew
          ? ServiceApproval.asNew(name: _name.text, description: _description.text, note: _note.text)
          : ServiceApproval.asExisting(_existingId!, note: _note.text);
      final done = await context.read<AdminApi>().approveServiceRequest(widget.request.id, approval);
      if (mounted) Navigator.of(context).pop(done);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      if (e.fieldErrors.isEmpty) showSnack(context, e.message);
      _form.currentState!.validate();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return AlertDialog(
      title: Text('Approve "${r.name}"'),
      content: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${r.garageName} will offer it ${serviceRequestTerms(r)}.',
                  style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('New service')),
                  ButtonSegment(value: false, label: Text('Already listed')),
                ],
                selected: {_asNew},
                onSelectionChanged: (v) => setState(() {
                  _asNew = v.first;
                  _serverErrors = const {};
                }),
              ),
              const SizedBox(height: 12),
              if (_asNew) ...[
                TextFormField(
                  key: const Key('approve-name'),
                  controller: _name,
                  maxLength: 100,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Name in the catalogue'),
                  validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the service name.' : _serverErrors['name'],
                ),
                TextFormField(
                  key: const Key('approve-description'),
                  controller: _description,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'Description (optional)'),
                  validator: (_) => _serverErrors['description'],
                ),
              ] else
                DropdownButtonFormField<int>(
                  dropdownColor: Colors.white,
                  key: const Key('approve-existing'),
                  initialValue: _existingId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Same as'),
                  items: [
                    for (final s in widget.services)
                      DropdownMenuItem(value: s.id, child: Text(s.isActive ? s.name : '${s.name} (hidden)')),
                  ],
                  onChanged: (v) => setState(() => _existingId = v),
                  validator: (v) => v == null ? 'Choose the service.' : _serverErrors['service_id'],
                ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('approve-note'),
                controller: _note,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Note for the shop (optional)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('approve-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Approving…' : 'Approve'),
        ),
      ],
    );
  }
}

