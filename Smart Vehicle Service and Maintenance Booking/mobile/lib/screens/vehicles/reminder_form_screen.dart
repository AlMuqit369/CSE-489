import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/maintenance.dart';
import '../../models/vehicle.dart';
import '../../services/api_client.dart';
import '../../services/vehicle_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/auth_shell.dart';
import '../../widgets/common.dart';

/// Add a reminder for [vehicle], or edit [reminder]. Pops with the saved reminder.
class ReminderFormScreen extends StatefulWidget {
  const ReminderFormScreen({super.key, required this.vehicle, this.reminder, this.initialTitle, this.initialDueDate});

  final Vehicle vehicle;
  final Reminder? reminder;

  /// Starting values for a new reminder, e.g. after a delivered booking.
  final String? initialTitle;
  final DateTime? initialDueDate;

  @override
  State<ReminderFormScreen> createState() => _ReminderFormScreenState();
}

DateTime _today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

DateTime _addMonths(DateTime d, int months) {
  final m = d.month - 1 + months;
  final y = d.year + m ~/ 12;
  final month = m % 12 + 1;
  final lastDay = DateTime(y, month + 1, 0).day;
  return DateTime(y, month, d.day > lastDay ? lastDay : d.day);
}

class _ReminderFormScreenState extends State<ReminderFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.reminder?.title ?? widget.initialTitle);
  late final _dueKm = TextEditingController(text: widget.reminder?.dueKm?.toString());
  late final _repeatMonths = TextEditingController(text: widget.reminder?.repeatMonths?.toString());
  late final _repeatKm = TextEditingController(text: widget.reminder?.repeatKm?.toString());
  late final _notes = TextEditingController(text: widget.reminder?.notes);
  late DateTime? _dueDate = widget.reminder?.dueDate ?? widget.initialDueDate;

  bool _saving = false;
  String? _formError;
  Map<String, String> _serverErrors = const {};

  bool get _isEdit => widget.reminder != null;

  @override
  void dispose() {
    for (final c in [_title, _dueKm, _repeatMonths, _repeatKm, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clear(String field) {
    if (_serverErrors.containsKey(field)) setState(() => _serverErrors = Map.of(_serverErrors)..remove(field));
  }

  Future<void> _pickDate() async {
    final today = _today();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate != null && !_dueDate!.isBefore(today) ? _dueDate! : _addMonths(today, 1),
      firstDate: today,
      lastDate: _addMonths(today, 120),
      helpText: 'Due date',
    );
    if (picked != null) {
      setState(() => _dueDate = picked);
      _clear('due_date');
    }
  }

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _formError = null;
      _serverErrors = const {};
    });
    final noDue = _dueDate == null && _dueKm.text.trim().isEmpty;
    if (!_formKey.currentState!.validate() || noDue) {
      if (noDue) setState(() => _serverErrors = {'due_date': 'Set a date, a mileage, or both.'});
      return;
    }
    final input = ReminderInput(
      title: _title.text,
      dueDate: _dueDate,
      dueKm: _int(_dueKm),
      repeatMonths: _int(_repeatMonths),
      repeatKm: _int(_repeatKm),
      notes: _notes.text,
    );
    setState(() => _saving = true);
    try {
      final api = context.read<VehicleApi>();
      final saved = _isEdit
          ? await api.updateReminder(widget.vehicle.id, widget.reminder!.id, input)
          : await api.addReminder(widget.vehicle.id, input);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = _today();
    final mileage = widget.vehicle.mileageKm;
    final dateError = _serverErrors['due_date'];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text(_isEdit ? 'Edit reminder' : 'New reminder'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_formError != null) FormErrorBanner(_formError!),
              Text(
                '${widget.vehicle.displayName} · ${widget.vehicle.registrationNumber}',
                style: const TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('reminder-title'),
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'What is due?', hintText: 'Oil change'),
                onChanged: (_) => _clear('title'),
                validator: (v) =>
                    (v ?? '').trim().length < 2 ? 'Say what is due, e.g. Oil change.' : _serverErrors['title'],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in reminderSuggestions)
                    ActionChip(
                      key: Key('suggest-$s'),
                      label: Text(s),
                      onPressed: () {
                        setState(() => _title.text = s);
                        _clear('title');
                      },
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Text('Due date', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _dueDate == null ? 'No date' : formatDate(_dueDate!),
                      key: const Key('reminder-due-date'),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: _dueDate == null ? AppColors.muted : AppColors.primaryDark,
                      ),
                    ),
                  ),
                  if (_dueDate != null)
                    IconButton(
                      key: const Key('reminder-clear-date'),
                      tooltip: 'Remove the date',
                      onPressed: () => setState(() => _dueDate = null),
                      icon: const Icon(Icons.close),
                    ),
                  TextButton.icon(
                    key: const Key('reminder-pick-date'),
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event_outlined),
                    label: const Text('Pick'),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (label, months) in const [('1 month', 1), ('3 months', 3), ('6 months', 6), ('1 year', 12)])
                    ChoiceChip(
                      key: Key('reminder-in-$months'),
                      label: Text('In $label'),
                      showCheckmark: false,
                      selected: _dueDate == _addMonths(today, months),
                      onSelected: (_) {
                        setState(() => _dueDate = _addMonths(today, months));
                        _clear('due_date');
                      },
                    ),
                ],
              ),
              if (dateError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(dateError, style: const TextStyle(color: AppColors.error, fontSize: 12)),
                ),
              const SizedBox(height: 20),
              TextFormField(
                key: const Key('reminder-due-km'),
                controller: _dueKm,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Or at mileage (km)',
                  helperText: mileage == null ? 'Whichever comes first.' : 'Now at ${formatKm(mileage)}. Whichever comes first.',
                ),
                onChanged: (_) {
                  _clear('due_odometer_km');
                  _clear('due_date');
                },
                validator: (v) {
                  final km = int.tryParse((v ?? '').trim());
                  if (km != null && mileage != null && km <= mileage) return 'Enter more than ${formatKm(mileage)}.';
                  return _serverErrors['due_odometer_km'];
                },
              ),
              const SizedBox(height: 20),
              Text('Repeat (optional)', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('reminder-repeat-months'),
                      controller: _repeatMonths,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Every … months', errorMaxLines: 3),
                      onChanged: (_) => _clear('repeat_months'),
                      validator: (v) => _serverErrors['repeat_months'],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('reminder-repeat-km'),
                      controller: _repeatKm,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Every … km', errorMaxLines: 3),
                      onChanged: (_) => _clear('repeat_km'),
                      validator: (v) => _serverErrors['repeat_km'],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'When you mark it done, the next one is set from that day and reading.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('reminder-notes'),
                controller: _notes,
                maxLines: 2,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'e.g. Synthetic 5W-30',
                  alignLabelWithHint: true,
                  errorText: _serverErrors['notes'],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('reminder-save'),
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(_isEdit ? 'Save changes' : 'Add reminder'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
