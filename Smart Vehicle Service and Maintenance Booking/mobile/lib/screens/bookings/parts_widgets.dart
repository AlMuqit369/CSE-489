import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/inventory.dart';
import '../../services/api_client.dart';
import '../../services/inventory_api.dart';
import '../../theme/app_theme.dart';
import '../inventory/inventory_widgets.dart';
import '../../widgets/glass.dart';

/// What the user chose in the use/return dialog.
typedef PartChoice = ({int partId, String name, String unit, double quantity, String note});

/// Asks which part to take from stock for a job, and how many.
Future<PartChoice?> askUsePart(BuildContext context) =>
    showGlassDialog<PartChoice>(context: context, builder: (_) => const _UsePartDialog());

/// Asks how much of [used] to put back in stock.
Future<PartChoice?> askReturnPart(BuildContext context, PartUsage used) =>
    showGlassDialog<PartChoice>(context: context, builder: (_) => _ReturnPartDialog(used: used));

class _UsePartDialog extends StatefulWidget {
  const _UsePartDialog();

  @override
  State<_UsePartDialog> createState() => _UsePartDialogState();
}

class _UsePartDialogState extends State<_UsePartDialog> {
  List<Part>? _parts;
  String? _loadError;
  Part? _part;
  final _qty = TextEditingController(text: '1');
  final _note = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await context.read<InventoryApi>().list();
      if (mounted) setState(() => _parts = list.parts);
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    final p = _part;
    final q = parseQty(_qty.text);
    setState(() {
      _error = p == null
          ? 'Choose a part.'
          : q == null || q <= 0
          ? 'Enter a quantity above 0.'
          : q > p.onHand
          ? 'Only ${p.qty(p.onHand)} in stock.'
          : null;
    });
    if (_error == null) {
      Navigator.pop(context, (partId: p!.id, name: p.name, unit: p.unit, quantity: q!, note: _note.text.trim()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final parts = _parts;
    Widget body;
    if (_loadError != null) {
      body = Text(_loadError!, style: const TextStyle(color: AppColors.error));
    } else if (parts == null) {
      body = const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
    } else if (parts.isEmpty) {
      body = const Text('The garage has no parts in its inventory yet.', style: TextStyle(color: AppColors.muted));
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<int>(
            dropdownColor: Colors.white,
            key: const Key('use-part-pick'),
            initialValue: _part?.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Part'),
            items: [
              for (final p in parts)
                DropdownMenuItem(
                  value: p.id,
                  enabled: p.onHand > 0,
                  child: Text(
                    '${p.name} (${p.qty(p.onHand)})',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.onHand > 0 ? null : AppColors.muted),
                  ),
                ),
            ],
            onChanged: (id) => setState(() => _part = parts.firstWhere((p) => p.id == id)),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('use-part-qty'),
            controller: _qty,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: qtyFormatters,
            decoration: InputDecoration(
              labelText: 'Quantity${_part == null ? '' : ' (${_part!.unit})'}',
              errorText: _error,
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('use-part-note'),
            controller: _note,
            maxLength: 255,
            decoration: const InputDecoration(labelText: 'Note (optional)'),
          ),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Use a part from stock'),
      content: SingleChildScrollView(child: body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        if (parts != null && parts.isNotEmpty)
          FilledButton(key: const Key('use-part-save'), onPressed: _save, child: const Text('Take from stock')),
      ],
    );
  }
}

class _ReturnPartDialog extends StatefulWidget {
  const _ReturnPartDialog({required this.used});

  final PartUsage used;

  @override
  State<_ReturnPartDialog> createState() => _ReturnPartDialogState();
}

class _ReturnPartDialogState extends State<_ReturnPartDialog> {
  late final _qty = TextEditingController(text: formatQty(widget.used.quantity));
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _save() {
    final u = widget.used;
    final q = parseQty(_qty.text);
    setState(() {
      _error = q == null || q <= 0
          ? 'Enter a quantity above 0.'
          : q > u.quantity
          ? 'Taken for this job: ${u.qtyText}.'
          : null;
    });
    if (_error == null) Navigator.pop(context, (partId: u.partId, name: u.name, unit: u.unit, quantity: q!, note: ''));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Return ${widget.used.name}'),
    content: TextField(
      key: const Key('return-part-qty'),
      controller: _qty,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: qtyFormatters,
      decoration: InputDecoration(
        labelText: 'Quantity back in stock (${widget.used.unit})',
        helperText: 'Taken for this job: ${widget.used.qtyText}',
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('return-part-save'), onPressed: _save, child: const Text('Return')),
    ],
  );
}
