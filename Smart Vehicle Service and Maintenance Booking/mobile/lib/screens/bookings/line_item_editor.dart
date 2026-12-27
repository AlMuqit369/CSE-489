import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/quotation.dart';
import '../../widgets/common.dart';
import '../../theme/app_theme.dart';

/// One editable line (labour, part or fee) of a quotation or invoice.
class EditableLine {
  EditableLine(this.type, {String description = '', double quantity = 1, double? unitPrice})
    : description = TextEditingController(text: description),
      quantity = TextEditingController(text: plain(quantity)),
      unitPrice = TextEditingController(text: unitPrice == null ? '' : plain(unitPrice));

  QuoteItemType type;
  final TextEditingController description;
  final TextEditingController quantity;
  final TextEditingController unitPrice;

  double get qty => double.tryParse(quantity.text.trim()) ?? 0;
  double get price => double.tryParse(unitPrice.text.trim()) ?? 0;

  QuotationItem toItem() =>
      QuotationItem(type: type, description: description.text.trim(), quantity: qty, unitPrice: price);

  void dispose() {
    description.dispose();
    quantity.dispose();
    unitPrice.dispose();
  }

  static String plain(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

/// Money and quantity input: digits with up to 2 decimals.
final decimalInput = FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

/// Card for editing one [EditableLine]: type, description, quantity and price.
class LineItemCard extends StatelessWidget {
  const LineItemCard({
    super.key,
    required this.line,
    required this.index,
    required this.onChanged,
    required this.onTypeChanged,
    required this.onRemove,
    this.error,
    this.keyPrefix = 'quote',
  });

  final EditableLine line;
  final int index;

  /// Quantity or price typed: the totals need redrawing.
  final VoidCallback onChanged;
  final ValueChanged<QuoteItemType> onTypeChanged;
  final VoidCallback onRemove;

  /// Error the server reported for this line.
  final String? error;

  /// Start of the widget keys, e.g. quote-line-0-price.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final line = this.line;
    final i = index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        key: Key('$keyPrefix-line-$i'),
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DropdownButton<QuoteItemType>(
                  dropdownColor: Colors.white,
                  key: Key('$keyPrefix-line-$i-type'),
                  value: line.type,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final t in QuoteItemType.values)
                      DropdownMenuItem(
                        value: t,
                        child: Row(children: [Icon(t.icon, size: 18), const SizedBox(width: 6), Text(t.label)]),
                      ),
                  ],
                  onChanged: (t) {
                    if (t != null) onTypeChanged(t);
                  },
                ),
                const Spacer(),
                Text(formatBdt(line.toItem().lineTotal), style: const TextStyle(fontWeight: FontWeight.w600)),
                IconButton(
                  key: Key('$keyPrefix-line-$i-remove'),
                  tooltip: 'Remove line',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: onRemove,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                children: [
                  TextFormField(
                    key: Key('$keyPrefix-line-$i-desc'),
                    controller: line.description,
                    maxLength: 255,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: switch (line.type) {
                        QuoteItemType.labor => 'Work to be done',
                        QuoteItemType.part => 'Part name',
                        QuoteItemType.fee => 'Fee',
                      },
                      isDense: true,
                      counterText: '',
                    ),
                    validator: (v) => (v ?? '').trim().length < 2 ? 'Describe this line.' : null,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 90,
                        child: TextFormField(
                          key: Key('$keyPrefix-line-$i-qty'),
                          controller: line.quantity,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [decimalInput],
                          onChanged: (_) => onChanged(),
                          decoration: InputDecoration(
                            labelText: line.type == QuoteItemType.labor ? 'Hours' : 'Qty',
                            isDense: true,
                          ),
                          validator: (v) => (double.tryParse((v ?? '').trim()) ?? 0) <= 0 ? '> 0' : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          key: Key('$keyPrefix-line-$i-price'),
                          controller: line.unitPrice,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [decimalInput],
                          onChanged: (_) => onChanged(),
                          decoration: InputDecoration(
                            labelText: line.type == QuoteItemType.labor ? 'Rate (৳)' : 'Unit price (৳)',
                            isDense: true,
                          ),
                          validator: (v) {
                            final n = double.tryParse((v ?? '').trim());
                            return n == null || n > 1000000 ? 'Enter a price.' : null;
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }

}
