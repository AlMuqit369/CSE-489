import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/booking.dart';
import '../../models/quotation.dart';
import '../../services/api_client.dart';
import '../../state/bookings_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'line_item_editor.dart';

/// Garage owner: builds and sends a new quotation version.
/// Starts from the latest version (or the booked service) and pops with the
/// updated [Booking] once sent.
class QuotationBuilderScreen extends StatefulWidget {
  const QuotationBuilderScreen({super.key, required this.booking});

  final Booking booking;

  @override
  State<QuotationBuilderScreen> createState() => _QuotationBuilderScreenState();
}

class _QuotationBuilderScreenState extends State<QuotationBuilderScreen> {
  final _formKey = GlobalKey<FormState>();
  late final List<EditableLine> _lines;
  late final TextEditingController _tax;
  late final TextEditingController _minutes;
  late final TextEditingController _validDays;
  late final TextEditingController _note;
  Map<String, String> _serverErrors = const {};
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    final b = widget.booking;
    final last = b.latestQuotation;
    _lines = last != null
        ? [
            for (final i in last.items)
              EditableLine(i.type, description: i.description, quantity: i.quantity, unitPrice: i.unitPrice),
          ]
        : [EditableLine(QuoteItemType.labor, description: b.serviceName, unitPrice: b.startingPrice)];
    _tax = TextEditingController(text: last == null || last.taxPercent == 0 ? '' : EditableLine.plain(last.taxPercent));
    _minutes = TextEditingController(text: last?.estimatedMinutes?.toString() ?? '');
    _validDays = TextEditingController(text: '7');
    _note = TextEditingController(text: last?.garageNote ?? '');
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _tax.dispose();
    _minutes.dispose();
    _validDays.dispose();
    _note.dispose();
    super.dispose();
  }

  QuotationDraft get _draft => QuotationDraft(
    items: _lines.map((l) => l.toItem()).toList(),
    taxPercent: double.tryParse(_tax.text.trim()) ?? 0,
    estimatedMinutes: int.tryParse(_minutes.text.trim()),
    validDays: int.tryParse(_validDays.text.trim()) ?? 7,
    garageNote: _note.text.trim().isEmpty ? null : _note.text.trim(),
  );

  void _addLine(QuoteItemType type) => setState(() => _lines.add(EditableLine(type)));

  void _removeLine(int index) {
    final removed = _lines[index];
    setState(() => _lines.removeAt(index));
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  Future<void> _send() async {
    setState(() => _serverErrors = const {});
    if (_lines.isEmpty) {
      showSnack(context, 'Add at least one line.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    final draft = _draft;
    setState(() => _sending = true);
    try {
      final booking = await context.read<BookingsController>().sendQuotation(widget.booking.id, draft);
      if (!mounted) return;
      showSnack(context, 'Quotation sent to ${widget.booking.customerName}');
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
    final b = widget.booking;
    final last = b.latestQuotation;
    final approved = b.approvedQuotation;
    final draft = _draft;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        title: Text(last == null ? 'New quotation' : 'Quotation v${last.version + 1}'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            if (last?.status == QuotationStatus.revisionRequested && (last!.customerNote ?? '').isNotEmpty)
              _banner(
                Icons.chat_bubble_outline,
                '${b.customerName} asked for changes: “${last.customerNote}”',
                AppColors.accent,
              ),
            if (approved != null)
              _banner(
                Icons.info_outline,
                'This version replaces the approved quotation (${formatBdt(approved.grandTotal)}). '
                'List all the work, including what is already approved. If the customer declines, '
                'the approved quotation stays.',
                AppColors.primary,
              )
            else if (last?.status == QuotationStatus.sent)
              _banner(
                Icons.info_outline,
                'Sending this replaces version ${last!.version}, which has not been answered yet.',
                AppColors.primary,
              ),
            for (var i = 0; i < _lines.length; i++)
              LineItemCard(
                line: _lines[i],
                index: i,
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
                    key: Key('quote-add-${t.apiValue}'),
                    avatar: Icon(t.icon, size: 18, color: AppColors.primary),
                    label: Text('Add ${t.label.toLowerCase()}'),
                    onPressed: () => _addLine(t),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('quote-tax'),
                    controller: _tax,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [decimalInput],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: 'Tax / VAT %', errorText: _serverErrors['tax_percent']),
                    validator: (v) => (double.tryParse((v ?? '').trim()) ?? 0) > 100 ? 'Max 100%' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: const Key('quote-minutes'),
                    controller: _minutes,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Time (min)',
                      errorText: _serverErrors['estimated_minutes'],
                    ),
                    validator: (v) {
                      final n = int.tryParse((v ?? '').trim());
                      return (v ?? '').trim().isNotEmpty && (n == null || n < 5 || n > 43200) ? '5 – 43,200' : null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('quote-valid-days'),
              controller: _validDays,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Valid for (days)',
                helperText: 'The customer must answer before it expires.',
                errorText: _serverErrors['valid_days'],
              ),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n == null || n < 1 || n > 30 ? 'Enter 1 – 30 days.' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('quote-note'),
              controller: _note,
              maxLines: 3,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Note for the customer (optional)',
                alignLabelWithHint: true,
                errorText: _serverErrors['garage_note'],
              ),
            ),
            const SizedBox(height: 8),
            _totals(draft),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('quote-send'),
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Icon(Icons.send),
              label: Text('Send ${formatBdt(draft.grandTotal)} quotation'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _banner(IconData icon, String text, Color color) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );

  Widget _totals(QuotationDraft d) {
    double sum(QuoteItemType t) => d.items.where((i) => i.type == t).fold(0.0, (a, i) => a + i.lineTotal);
    Widget row(String label, double v, {bool bold = false, Key? key}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null)),
          ),
          Text(
            formatBdt(v),
            key: key,
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
          ),
        ],
      ),
    );
    return AppCard(
      child: Column(
        children: [
          row('Labour', sum(QuoteItemType.labor)),
          row('Parts', sum(QuoteItemType.part)),
          if (sum(QuoteItemType.fee) > 0) row('Other charges', sum(QuoteItemType.fee)),
          if (d.taxAmount > 0) row('Tax (${EditableLine.plain(d.taxPercent)}%)', d.taxAmount),
          const Divider(),
          row('Total', d.grandTotal, bold: true, key: const Key('quote-total')),
        ],
      ),
    );
  }
}
