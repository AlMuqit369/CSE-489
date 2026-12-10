import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/admin.dart';
import '../../services/admin_api.dart';
import '../../services/api_client.dart';
import '../../state/admin_changes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'admin_widgets.dart';

/// Admin tab: the service catalogue garages pick from.
class AdminServicesScreen extends StatefulWidget {
  const AdminServicesScreen({super.key});

  @override
  State<AdminServicesScreen> createState() => _AdminServicesScreenState();
}

class _AdminServicesScreenState extends State<AdminServicesScreen> {
  List<AdminService> _services = const [];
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
      final list = await context.read<AdminApi>().services();
      if (mounted) setState(() => _services = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([AdminService? service]) async {
    final saved = await showDialog<AdminService>(
      context: context,
      builder: (_) => ServiceFormDialog(service: service),
    );
    if (saved == null || !mounted) return;
    showSnack(context, service == null ? 'Service added' : 'Service saved');
    _changes.changed(); // reloads this list and the overview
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
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('Service catalogue')),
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
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
      children: [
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
