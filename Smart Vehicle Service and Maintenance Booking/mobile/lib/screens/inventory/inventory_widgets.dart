import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/inventory.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/product_widgets.dart';
import '../../widgets/glass.dart';

/// Digits with up to 2 decimals.
final qtyFormatters = [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))];

double? parseQty(String text) => double.tryParse(text.trim());

class StockPill extends StatelessWidget {
  const StockPill(this.status, {super.key});

  final StockStatus status;

  @override
  Widget build(BuildContext context) => StatusPill(label: status.label, color: status.color, icon: status.icon);
}

/// A part in the inventory list.
class PartTile extends StatelessWidget {
  const PartTile({super.key, required this.part, this.onTap});

  final Part part;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = part;
    return AppCard(
      key: Key('part-${p.id}'),
      onTap: onTap,
      child: Row(
        children: [
          if (p.photos.isNotEmpty)
            ClipOval(
              child: SizedBox.square(
                dimension: 44,
                child: ProductImage(photo: p.photos.first, category: p.category, iconSize: 20),
              ),
            )
          else
            CircleAvatar(
              radius: 22,
              backgroundColor: p.status.color.withValues(alpha: 0.12),
              child: Icon(Icons.inventory_2_outlined, color: p.status.color),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                Text(
                  [
                    if (p.sku != null) p.sku!,
                    if (p.minimum > 0) 'min ${p.qty(p.minimum)}',
                    if (p.sellingPrice != null) '${formatBdt(p.sellingPrice!)} each',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                if (p.needsRestock || !p.active || p.listed) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (!p.active)
                        const StatusPill(label: 'Archived', color: AppColors.muted)
                      else ...[
                        if (p.needsRestock) StockPill(p.status),
                        if (p.listed)
                          StatusPill(
                            key: Key('part-in-shop-${p.id}'),
                            label: p.discount == null ? 'In the shop' : 'In the shop · ${p.discount}% off',
                            color: AppColors.primary,
                            icon: Icons.storefront_outlined,
                          ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatQty(p.onHand),
                key: Key('part-qty-${p.id}'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: p.status.color),
              ),
              Text(p.unit, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
          ),
        ],
      ),
    );
  }
}

/// One line of a part's stock ledger.
class MovementTile extends StatelessWidget {
  const MovementTile({super.key, required this.movement, required this.unit});

  final StockMovement movement;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final m = movement;
    final up = m.quantity > 0;
    final color = up ? AppColors.primary : AppColors.error;
    final when = m.createdAt;
    final detail = [
      if (m.bookingCode != null) m.bookingCode!,
      if (m.supplierName != null) m.supplierName!,
      if (m.unitCost != null) '${formatBdt(m.unitCost!)} each',
      if (m.recordedBy != null) m.recordedBy!,
      if (when != null) '${when.day} ${monthShort(when)}, ${formatTime(when)}',
    ].join(' · ');
    return Padding(
      key: Key('movement-${m.id}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(m.type.icon, size: 20, color: AppColors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.note ?? m.type.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (detail.isNotEmpty) Text(detail, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${up ? '+' : '−'}${formatQty(m.quantity.abs())}',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
              Text('left ${formatQty(m.quantityAfter)}', style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Asks for a stock movement and runs [submit] with it; server field errors
/// show in the dialog. Returns true once [submit] succeeded.
Future<bool> askMovement(
  BuildContext context, {
  required Part part,
  required MovementType type,
  required Future<void> Function(MovementInput input) submit,
}) async =>
    await showGlassDialog<bool>(
      context: context,
      builder: (_) => _MovementDialog(part: part, type: type, submit: submit),
    ) ==
    true;

class _MovementDialog extends StatefulWidget {
  const _MovementDialog({required this.part, required this.type, required this.submit});

  final Part part;
  final MovementType type;
  final Future<void> Function(MovementInput input) submit;

  @override
  State<_MovementDialog> createState() => _MovementDialogState();
}

class _MovementDialogState extends State<_MovementDialog> {
  late final _qty = TextEditingController(
    text: widget.type == MovementType.adjustment ? formatQty(widget.part.onHand) : '',
  );
  late final _cost = TextEditingController(
    text: widget.part.unitCost == null ? '' : formatQty(widget.part.unitCost!),
  );
  late final _supplier = TextEditingController(text: widget.part.supplierName ?? '');
  final _note = TextEditingController();
  Map<String, String> _errors = const {};
  bool _saving = false;

  bool get _isIn => widget.type == MovementType.stockIn;
  bool get _isAdjust => widget.type == MovementType.adjustment;

  @override
  void dispose() {
    for (final c in [_qty, _cost, _supplier, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final q = parseQty(_qty.text);
    final errors = <String, String>{
      if (q == null || (!_isAdjust && q <= 0))
        _isAdjust ? 'counted_quantity' : 'quantity': _isAdjust ? 'Enter the quantity you counted.' : 'Enter a quantity above 0.',
      if (!_isAdjust && widget.type == MovementType.stockOut && q != null && q > widget.part.onHand)
        'quantity': 'Only ${widget.part.qty(widget.part.onHand)} in stock.',
      if (_isAdjust && _note.text.trim().isEmpty) 'note': 'Say why the count changed.',
    };
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.submit(MovementInput(
        type: widget.type,
        quantity: _isAdjust ? null : q,
        countedQuantity: _isAdjust ? q : null,
        unitCost: _isIn ? parseQty(_cost.text) : null,
        supplierName: _isIn ? _supplier.text : '',
        note: _note.text,
      ));
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _errors = e.fieldErrors.isEmpty ? {'quantity': e.message} : e.fieldErrors);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.part;
    final title = switch (widget.type) {
      MovementType.stockIn => 'Stock in: ${p.name}',
      MovementType.stockOut => 'Stock out: ${p.name}',
      MovementType.adjustment => 'Adjust count: ${p.name}',
    };
    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('In stock: ${p.qty(p.onHand)}', style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 8),
            TextField(
              key: const Key('movement-qty'),
              controller: _qty,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: qtyFormatters,
              decoration: InputDecoration(
                labelText: _isAdjust ? 'Counted on the shelf (${p.unit})' : 'Quantity (${p.unit})',
                errorText: _errors['quantity'] ?? _errors['counted_quantity'],
                errorMaxLines: 2,
              ),
            ),
            if (_isIn) ...[
              const SizedBox(height: 8),
              TextField(
                key: const Key('movement-cost'),
                controller: _cost,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: qtyFormatters,
                decoration: InputDecoration(labelText: 'Cost each (BDT, optional)', errorText: _errors['unit_cost']),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('movement-supplier'),
                controller: _supplier,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'Supplier (optional)', errorText: _errors['supplier_name']),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key: const Key('movement-note'),
              controller: _note,
              maxLength: 255,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: _isAdjust ? 'Reason' : 'Note (optional)',
                hintText: _isAdjust ? 'e.g. Damaged, recount' : (_isIn ? 'e.g. Bill #77' : 'e.g. Sold over the counter'),
                errorText: _errors['note'],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          key: const Key('movement-save'),
          onPressed: _saving ? null : _save,
          child: Text(_isAdjust ? 'Save count' : 'Save'),
        ),
      ],
    );
  }
}
