import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/service_request.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../utils/validators.dart';
import '../../widgets/common.dart';
import '../../widgets/reason_dialog.dart';
import '../../widgets/glass.dart';

Color serviceRequestColor(ServiceRequestStatus s) => switch (s) {
  ServiceRequestStatus.pending => AppColors.pending,
  ServiceRequestStatus.approved => AppColors.primary,
  ServiceRequestStatus.rejected => AppColors.error,
  ServiceRequestStatus.withdrawn => AppColors.muted,
};

String serviceRequestTerms(ServiceRequest r) =>
    ['from ${formatBdt(r.startingPrice)}', if (r.estimatedMinutes != null) '${r.estimatedMinutes} min'].join(' · ');

/// Shop owner: the new services this branch asked for, with the admin's
/// answer, and a button to ask for another.
class ServiceRequestsSection extends StatefulWidget {
  const ServiceRequestsSection({super.key});

  @override
  State<ServiceRequestsSection> createState() => _ServiceRequestsSectionState();
}

class _ServiceRequestsSectionState extends State<ServiceRequestsSection> {
  List<ServiceRequest>? _requests;
  String? _error;
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await context.read<GarageApi>().myServiceRequests();
      if (mounted) setState(() => _requests = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _ask() async {
    final created = await showGlassDialog<ServiceRequest>(context: context, builder: (_) => const RequestServiceDialog());
    if (created == null || !mounted) return;
    showSnack(context, 'Sent to the admin. You will see the answer here.');
    setState(() => _requests = [created, ...?_requests]);
  }

  Future<void> _withdraw(ServiceRequest r) async {
    final ok = await askForReason(
      context,
      title: 'Withdraw "${r.name}"?',
      message: 'The admin will no longer see this request.',
      confirmLabel: 'Withdraw',
      askReason: false,
    );
    if (ok == null || !mounted) return;
    setState(() => _busy.add(r.id));
    try {
      final updated = await context.read<GarageApi>().withdrawServiceRequest(r.id);
      if (!mounted) return;
      setState(() => _requests = [for (final x in _requests!) x.id == r.id ? updated : x]);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
      _load();
    } finally {
      if (mounted) setState(() => _busy.remove(r.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests = _requests;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Don't see a service you offer?", style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              const Text(
                'Ask the admin to add it. Once approved, it is added to your services at your price.',
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('service-request-new'),
                onPressed: _ask,
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Request a new service'),
              ),
            ],
          ),
        ),
        if (_error != null && requests == null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.error))),
        if (requests != null && requests.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Your requests', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final r in requests) ...[
            AppCard(
              key: Key('service-request-${r.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                      StatusPill(label: r.status.label, color: serviceRequestColor(r.status)),
                    ],
                  ),
                  Text(serviceRequestTerms(r), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                  if (r.status == ServiceRequestStatus.approved && r.serviceName != null && r.serviceName != r.name)
                    Text('Added as "${r.serviceName}"', style: const TextStyle(fontSize: 13)),
                  if ((r.adminNote ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Admin: ${r.adminNote}',
                        style: TextStyle(
                          fontSize: 13,
                          color: r.status == ServiceRequestStatus.rejected ? AppColors.error : AppColors.primaryDark,
                        ),
                      ),
                    ),
                  if (r.status == ServiceRequestStatus.pending)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        key: Key('service-request-${r.id}-withdraw'),
                        onPressed: _busy.contains(r.id) ? null : () => _withdraw(r),
                        child: const Text('Withdraw'),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

/// Name, description, price and duration of a service to ask for. Pops with
/// the created [ServiceRequest].
class RequestServiceDialog extends StatefulWidget {
  const RequestServiceDialog({super.key});

  @override
  State<RequestServiceDialog> createState() => _RequestServiceDialogState();
}

class _RequestServiceDialogState extends State<RequestServiceDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  final _minutes = TextEditingController();
  Map<String, String> _serverErrors = const {};
  bool _sending = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _price.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _serverErrors = const {});
    if (!_form.currentState!.validate()) return;
    setState(() => _sending = true);
    try {
      final created = await context.read<GarageApi>().requestService(ServiceRequestInput(
        name: _name.text,
        description: _description.text,
        startingPrice: double.parse(_price.text.trim().replaceAll(',', '')),
        estimatedMinutes: int.tryParse(_minutes.text.trim()),
      ));
      if (mounted) Navigator.of(context).pop(created);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      if (e.fieldErrors.isEmpty) showSnack(context, e.message);
      _form.currentState!.validate();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Request a new service'),
      content: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('service-request-name'),
                controller: _name,
                autofocus: true,
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Service name', hintText: 'e.g. Ceramic coating'),
                validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the service name.' : _serverErrors['name'],
              ),
              TextFormField(
                key: const Key('service-request-description'),
                controller: _description,
                maxLines: 2,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'What it includes (optional)'),
                validator: (_) => _serverErrors['description'],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('service-request-price'),
                      controller: _price,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: const InputDecoration(labelText: 'Price', prefixText: '৳ '),
                      validator: (v) => Validators.price(v) ?? _serverErrors['starting_price'],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('service-request-minutes'),
                      controller: _minutes,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Duration', suffixText: 'min'),
                      validator: (v) => Validators.minutes(v) ?? _serverErrors['estimated_minutes'],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('service-request-send'),
          onPressed: _sending ? null : _send,
          child: Text(_sending ? 'Sending…' : 'Send to admin'),
        ),
      ],
    );
  }
}
