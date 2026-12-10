import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/booking.dart';
import '../../models/invoice.dart';
import '../../models/quotation.dart';
import '../../services/api_client.dart';
import '../../state/bookings_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'line_item_editor.dart';

/// Garage owner: checks the final bill and issues it to the customer.
/// Starts from the approved quotation (or the listed price) and pops with the
/// updated [Booking] once issued.
class InvoiceBuilderScreen extends StatefulWidget {
  const InvoiceBuilderScreen({super.key, required this.booking});

  final Booking booking;

  @override
  State<InvoiceBuilderScreen> createState() => _InvoiceBuilderScreenState();
}

class _InvoiceBuilderScreenState extends State<InvoiceBuilderScreen> {
  final _formKey = GlobalKey<FormState>();
  late final List<EditableLine> _lines;
  late final TextEditingController _tax;
  final _discount = TextEditingController();
  final _dueDays = TextEditingController(text: '0');
  final _warranty = TextEditingController(text: '0');
  final _notes = TextEditingController();
  Map<String, String> _serverErrors = const {};
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    final b = widget.booking;
    final draft = b.invoiceDraft;
    final items = draft?.items ??
        [QuotationItem(type: QuoteItemType.labor, description: b.serviceName, quantity: 1, unitPrice: b.startingPrice)];
    _lines = [
      for (final i in items) EditableLine(i.type, description: i.description, quantity: i.quantity, unitPrice: i.unitPrice),
    ];
    final tax = draft?.taxPercent ?? 0;
    _tax = TextEditingController(text: tax == 0 ? '' : EditableLine.plain(tax));
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    for (final c in [_tax, _discount, _dueDays, _warranty, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  InvoiceInput get _input => InvoiceInput(
    items: _lines.map((l) => l.toItem()).toList(),
    taxPercent: double.tryParse(_tax.text.trim()) ?? 0,
    discount: double.tryParse(_discount.text.trim()) ?? 0,
    dueDays: int.tryParse(_dueDays.text.trim()) ?? 0,
    warrantyMonths: int.tryParse(_warranty.text.trim()) ?? 0,
    notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
  );

  void _removeLine(int index) {
    final removed = _lines[index];
    setState(() => _lines.removeAt(index));
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  Future<void> _issue() async {
    setState(() => _serverErrors = const {});
    if (_lines.isEmpty) {
      showSnack(context, 'Add at least one line.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final input = _input;
    setState(() => _sending = true);
    try {
      final booking = await context.read<BookingsController>().issueInvoice(widget.booking.id, input);
      if (!mounted) return;
      showSnack(context, 'Invoice ${booking.invoice?.number ?? ''} sent to ${widget.booking.customerName}');
      Navigator.of(context).pop(booking);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _serverErrors = e.fieldErrors);
      showSnack(context, e.fieldErrors['items'] ?? e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final input = _input;
    final fromQuote = widget.booking.invoiceDraft?.fromQuotation ?? false;
    return Scaffold(
      appBar: AppBar(backgroundColor: AppColors.mint, title: const Text('New invoice')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, color: AppColors.primary, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      fromQuote
                          ? 'Copied from the quotation the customer approved. Add anything else that was used.'
                          : 'No quotation was approved, so this starts at the listed price.',
                    ),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < _lines.length; i++)
              LineItemCard(
                key: ValueKey(_lines[i]),
                line: _lines[i],
                index: i,
                keyPrefix: 'invoice',
                error: _serverErrors['items.$i'],
                onChanged: () => setState(() {}),
                onTypeChanged: (t) => setState(() => _lines[i].type = t),
                onRemove: () => _removeLine(i),
              ),
            Wrap(
              spacing: 8,
              children: [
                for (final t in QuoteItemType.values)
                  ActionChip(
                    key: Key('invoice-add-${t.apiValue}'),
                    avatar: Icon(t.icon, size: 18, color: AppColors.primary),
                    label: Text('Add ${t.label.toLowerCase()}'),
                    onPressed: () => setState(() => _lines.add(EditableLine(t))),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('invoice-discount'),
                    controller: _discount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [decimalInput],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: 'Discount (৳)', errorText: _serverErrors['discount_amount']),
                    validator: (v) =>
                        (double.tryParse((v ?? '').trim()) ?? 0) > input.subtotal ? 'More than the subtotal' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: const Key('invoice-tax'),
                    controller: _tax,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [decimalInput],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: 'Tax / VAT %', errorText: _serverErrors['tax_percent']),
                    validator: (v) => (double.tryParse((v ?? '').trim()) ?? 0) > 100 ? 'Max 100%' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('invoice-due-days'),
              controller: _dueDays,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Due in (days)',
                helperText: input.dueDays == 0 ? 'Due when the customer collects the vehicle' : null,
                errorText: _serverErrors['due_days'],
              ),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n == null || n > 30 ? 'Enter 0 – 30 days.' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('invoice-warranty'),
              controller: _warranty,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Warranty (months)',
                helperText: 'Shown in the service history. 0 for none.',
                errorText: _serverErrors['warranty_months'],
              ),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n == null || n > 60 ? 'Enter 0 – 60 months.' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('invoice-notes'),
              controller: _notes,
              maxLines: 2,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Note on the invoice (optional)',
                hintText: 'e.g. Keep the old pads for inspection',
                alignLabelWithHint: true,
                errorText: _serverErrors['notes'],
              ),
            ),
            const SizedBox(height: 8),
            AppCard(
              child: Column(
                children: [
                  _row('Subtotal', input.subtotal),
                  if (input.appliedDiscount > 0) _row('Discount', -input.appliedDiscount),
                  if (input.taxAmount > 0) _row('Tax (${EditableLine.plain(input.taxPercent)}%)', input.taxAmount),
                  const Divider(),
                  _row('Total', input.total, bold: true, key: const Key('invoice-total')),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('invoice-issue'),
              onPressed: _sending ? null : _issue,
              icon: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Icon(Icons.receipt_long),
              label: Text('Issue ${formatBdt(input.total)} invoice'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, double v, {bool bold = false, Key? key}) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null))),
        Text(
          v < 0 ? '– ${formatBdt(-v)}' : formatBdt(v),
          key: key,
          style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
        ),
      ],
    ),
  );
}
