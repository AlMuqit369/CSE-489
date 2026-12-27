import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/booking.dart';
import '../../models/quotation.dart';
import '../../services/api_client.dart';
import '../../state/bookings_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';

/// Items every inspection starts with. The garage can add its own.
const defaultChecklist = [
  'Engine',
  'Brakes',
  'Tyres',
  'Battery',
  'Lights & electrics',
  'Suspension & steering',
  'Fluids & leaks',
  'AC & cooling',
];

class _Item {
  _Item(this.name, {this.condition, String? notes, String? action, this.custom = false})
    : notes = TextEditingController(text: notes ?? ''),
      action = TextEditingController(text: action ?? '');

  final String name;
  final bool custom;
  FindingCondition? condition; // null = not checked, left out of the report
  final TextEditingController notes;
  final TextEditingController action;

  void dispose() {
    notes.dispose();
    action.dispose();
  }
}

/// Garage owner: writes or edits the inspection report for a booking.
/// Pops with the updated [Booking] after saving.
class InspectionFormScreen extends StatefulWidget {
  const InspectionFormScreen({super.key, required this.booking});

  final Booking booking;

  @override
  State<InspectionFormScreen> createState() => _InspectionFormScreenState();
}

class _InspectionFormScreenState extends State<InspectionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _summary;
  late final TextEditingController _odometer;
  late final List<_Item> _items;
  Map<String, String> _serverErrors = const {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.booking.inspection;
    _summary = TextEditingController(text: existing?.summary ?? '');
    _odometer = TextEditingController(text: existing?.odometerKm?.toString() ?? '');
    final saved = {for (final f in existing?.findings ?? const <InspectionFinding>[]) f.itemName: f};
    _items = [
      for (final name in defaultChecklist)
        _Item(
          name,
          condition: saved[name]?.condition,
          notes: saved[name]?.notes,
          action: saved[name]?.recommendedAction,
        ),
      for (final f in saved.values)
        if (!defaultChecklist.contains(f.itemName))
          _Item(f.itemName, condition: f.condition, notes: f.notes, action: f.recommendedAction, custom: true),
    ];
  }

  @override
  void dispose() {
    _summary.dispose();
    _odometer.dispose();
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  List<_Item> get _checked => _items.where((i) => i.condition != null).toList();

  Future<void> _addItem() async {
    final name = await showGlassDialog<String>(context: context, builder: (_) => const _AddItemDialog());
    if (name == null || name.isEmpty || !mounted) return;
    if (_items.any((i) => i.name.toLowerCase() == name.toLowerCase())) {
      showSnack(context, '"$name" is already on the list');
      return;
    }
    setState(() => _items.add(_Item(name, condition: FindingCondition.attention, custom: true)));
  }

  Future<void> _save() async {
    setState(() => _serverErrors = const {});
    if (!_formKey.currentState!.validate()) return;
    final checked = _checked;
    final report = Inspection(
      summary: _summary.text.trim(),
      odometerKm: int.tryParse(_odometer.text.trim()),
      findings: [
        for (final i in checked)
          InspectionFinding(
            itemName: i.name,
            condition: i.condition!,
            notes: i.notes.text.trim().isEmpty ? null : i.notes.text.trim(),
            recommendedAction: i.action.text.trim().isEmpty ? null : i.action.text.trim(),
          ),
      ],
    );

    setState(() => _saving = true);
    try {
      final booking = await context.read<BookingsController>().saveInspection(widget.booking.id, report);
      if (!mounted) return;
      showSnack(context, 'Inspection report saved');
      Navigator.of(context).pop(booking);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Map "findings.N" (index among checked items) back to the item's name.
      final errors = <String, String>{};
      e.fieldErrors.forEach((key, value) {
        final m = RegExp(r'^findings\.(\d+)$').firstMatch(key);
        final index = m == null ? null : int.parse(m.group(1)!);
        errors[index != null && index < checked.length ? 'item:${checked[index].name}' : key] = value;
      });
      setState(() => _serverErrors = errors);
      showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final checked = _checked.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Inspection report')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(b.vehicleType.icon, color: AppColors.primary),
                title: Text('${b.vehicleName} · ${b.vehicleRegistration}'),
                subtitle: Text(
                  b.issueDescription == null || b.issueDescription!.isEmpty
                      ? b.serviceName
                      : '${b.serviceName}\nCustomer says: ${b.issueDescription}',
                ),
                isThreeLine: b.issueDescription != null && b.issueDescription!.isNotEmpty,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('inspection-odometer'),
              controller: _odometer,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Odometer reading (km)',
                prefixIcon: const Icon(Icons.speed),
                errorText: _serverErrors['odometer_km'],
              ),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                final bad = (v ?? '').trim().isNotEmpty && (n == null || n > 2000000);
                return bad ? 'Enter a reading up to 2,000,000 km.' : null;
              },
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: Text('Checklist', style: Theme.of(context).textTheme.titleMedium)),
                Text('$checked checked', style: const TextStyle(color: AppColors.muted)),
              ],
            ),
            const Text(
              'Mark what you checked. Items left blank are not included.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _items.length; i++) _itemCard(i),
            TextButton.icon(
              key: const Key('inspection-add-item'),
              onPressed: _addItem,
              icon: const Icon(Icons.add),
              label: const Text('Add checklist item'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('inspection-summary'),
              controller: _summary,
              maxLines: 4,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Summary for the customer',
                hintText: 'What you found and what you recommend',
                alignLabelWithHint: true,
                errorText: _serverErrors['summary'],
              ),
              validator: (v) => (v ?? '').trim().length < 5 ? 'Describe what you found (at least 5 characters).' : null,
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('inspection-save'),
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : Text(b.inspection == null ? 'Save report' : 'Update report'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemCard(int index) {
    final item = _items[index];
    final error = _serverErrors['item:${item.name}'];
    final needsDetail = item.condition == FindingCondition.attention || item.condition == FindingCondition.urgent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        key: Key('inspection-item-$index'),
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                if (item.custom)
                  IconButton(
                    tooltip: 'Remove item',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      final removed = _items[index];
                      setState(() => _items.removeAt(index));
                      // Its text fields are still mounted until the next frame.
                      WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
                    },
                  ),
              ],
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final c in FindingCondition.values)
                  ChoiceChip(
                    key: Key('inspection-item-$index-${c.apiValue}'),
                    label: Text(c.label),
                    selected: item.condition == c,
                    selectedColor: c.color.withValues(alpha: 0.18),
                    labelStyle: TextStyle(color: item.condition == c ? c.color : null, fontSize: 13),
                    visualDensity: VisualDensity.compact,
                    // Tapping the selected chip again clears it.
                    onSelected: (_) => setState(() => item.condition = item.condition == c ? null : c),
                  ),
              ],
            ),
            if (needsDetail) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  children: [
                    TextField(
                      key: Key('inspection-item-$index-notes'),
                      controller: item.notes,
                      maxLength: 500,
                      decoration: const InputDecoration(labelText: 'What is wrong?', isDense: true, counterText: ''),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: Key('inspection-item-$index-action'),
                      controller: item.action,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        labelText: 'Recommended action',
                        isDense: true,
                        counterText: '',
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(error, style: const TextStyle(color: AppColors.error, fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }
}

class _AddItemDialog extends StatefulWidget {
  const _AddItemDialog();

  @override
  State<_AddItemDialog> createState() => _AddItemDialogState();
}

class _AddItemDialogState extends State<_AddItemDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() => Navigator.of(context).pop(_name.text.trim().replaceAll(RegExp(r'\s+'), ' '));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add checklist item'),
      content: TextField(
        key: const Key('inspection-new-item'),
        controller: _name,
        autofocus: true,
        maxLength: 120,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Item', hintText: 'e.g. Wiper blades'),
        onSubmitted: (_) => _add(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('inspection-new-item-add'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: _add,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
