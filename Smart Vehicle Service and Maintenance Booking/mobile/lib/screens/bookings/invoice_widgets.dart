import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/invoice.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'line_item_editor.dart';
import '../../widgets/glass.dart';

/// The invoice as both sides see it: number, amount due, lines, totals and payments.
class InvoiceCard extends StatelessWidget {
  const InvoiceCard({super.key, required this.invoice});

  final Invoice invoice;

  @override
  Widget build(BuildContext context) {
    final inv = invoice;
    final paid = inv.status == InvoiceStatus.paid;
    return AppCard(
      key: const Key('invoice-card'),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: paid ? const Color(0xFF2E7D32).withValues(alpha: 0.08) : AppColors.sage,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(inv.number, key: const Key('invoice-number'),
                          style: const TextStyle(color: AppColors.muted, letterSpacing: 0.5)),
                      const SizedBox(height: 4),
                      Text(paid ? 'PAID' : 'TOTAL DUE',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted)),
                      Text(
                        formatBdt(paid ? inv.total : inv.balance),
                        key: const Key('invoice-due'),
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                      ),
                    ],
                  ),
                ),
                StatusPill(label: inv.status.label, color: inv.status.color),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final i in inv.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Icon(i.type.icon, size: 18, color: AppColors.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(i.description),
                              Text(
                                '${i.type.label} · ${EditableLine.plain(i.quantity)} × ${formatBdt(i.unitPrice)}',
                                style: const TextStyle(fontSize: 12, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                        Text(formatBdt(i.lineTotal)),
                      ],
                    ),
                  ),
                const Divider(),
                _row('Subtotal', formatBdt(inv.subtotal)),
                if (inv.discount > 0) _row('Discount', '– ${formatBdt(inv.discount)}'),
                if (inv.taxAmount > 0) _row('VAT (${EditableLine.plain(inv.taxPercent)}%)', formatBdt(inv.taxAmount)),
                _row('Total', formatBdt(inv.total), bold: true),
                if (inv.amountPaid > 0 && !paid) ...[
                  _row('Paid so far', '– ${formatBdt(inv.amountPaid)}'),
                  _row('Balance', formatBdt(inv.balance), bold: true),
                ],
                const SizedBox(height: 6),
                Text(
                  [
                    if (inv.issuedAt != null) 'Issued ${formatDate(inv.issuedAt!)}',
                    if (paid && inv.paidAt != null)
                      'Paid ${formatDate(inv.paidAt!)}'
                    else if (inv.dueAt != null)
                      'Due ${formatDate(inv.dueAt!)}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                if ((inv.warrantyMonths ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        const Icon(Icons.verified_user_outlined, size: 16, color: AppColors.primary),
                        const SizedBox(width: 6),
                        Text(
                          '${inv.warrantyMonths}-month warranty',
                          key: const Key('invoice-warranty-line'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                if (inv.notes != null && inv.notes!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('“${inv.notes}”'),
                  ),
                if (inv.payments.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('Payments', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  for (final p in inv.payments) _PaymentRow(payment: p),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null))),
        Text(value, style: TextStyle(fontWeight: bold ? FontWeight.w700 : null)),
      ],
    ),
  );
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.payment});

  final Payment payment;

  @override
  Widget build(BuildContext context) {
    final p = payment;
    final failed = p.status == PaymentStatus.failed;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(p.method.icon, size: 18, color: failed ? AppColors.error : AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.description),
                Text(
                  [
                    '${formatDate(p.createdAt)} ${formatTime(p.createdAt)}',
                    if (p.reference != null) 'Ref ${p.reference}',
                    if (p.note != null) p.note!,
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatBdt(p.amount),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  decoration: failed ? TextDecoration.lineThrough : null,
                  color: failed ? AppColors.muted : null,
                ),
              ),
              Text(p.status.label, style: TextStyle(fontSize: 12, color: p.status.color)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Garage owner: record money received at the counter. Returns null if dismissed.
Future<PaymentInput?> askPayment(BuildContext context, {required double balance}) =>
    showGlassDialog<PaymentInput>(context: context, builder: (_) => _PaymentDialog(balance: balance));

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({required this.balance});

  final double balance;

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: EditableLine.plain(widget.balance));
  final _reference = TextEditingController();
  final _note = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _note.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      PaymentInput(
        amount: double.parse(_amount.text.trim()),
        method: _method,
        reference: _reference.text.trim().isEmpty ? null : _reference.text.trim(),
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Record a payment'),
      content: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${formatBdt(widget.balance)} still owed.', style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in PaymentMethod.values)
                    ChoiceChip(
                      key: Key('payment-method-${m.apiValue}'),
                      avatar: Icon(m.icon, size: 18),
                      label: Text(m.label),
                      selected: _method == m,
                      onSelected: (_) => setState(() => _method = m),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('payment-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [decimalInput],
                decoration: const InputDecoration(labelText: 'Amount received (৳)'),
                validator: (v) {
                  final n = double.tryParse((v ?? '').trim());
                  if (n == null || n <= 0) return 'Enter the amount received.';
                  if (n > widget.balance) return 'More than the ${formatBdt(widget.balance)} owed.';
                  return null;
                },
              ),
              if (_method != PaymentMethod.cash) ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('payment-reference'),
                  controller: _reference,
                  maxLength: 120,
                  inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
                  decoration: InputDecoration(
                    labelText: _method == PaymentMethod.mobileBanking ? 'Transaction ID' : 'Card slip number (optional)',
                    helperText: _method == PaymentMethod.mobileBanking ? 'From the bKash / Nagad message' : null,
                    counterText: '',
                  ),
                  validator: (v) => _method == PaymentMethod.mobileBanking && (v ?? '').trim().isEmpty
                      ? 'Enter the transaction ID.'
                      : null,
                ),
              ],
              TextField(
                key: const Key('payment-note'),
                controller: _note,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'Note (optional)', counterText: ''),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('payment-save'), onPressed: _save, child: const Text('Record payment')),
      ],
    );
  }
}

/// What the customer chose in the payment panel.
enum PayChoice { mobileBanking, card, atGarage }

/// Customer: choose how to pay the invoice (as in the design: mobile banking,
/// card or cash at the garage) and pay. Online payment goes through the
/// sandbox gateway; no card or account details are asked for.
class PayInvoicePanel extends StatefulWidget {
  const PayInvoicePanel({super.key, required this.balance, required this.onPay, this.busy = false});

  final double balance;
  final bool busy;

  /// Called with the chosen online method once the customer confirms in the
  /// sandbox dialog; `simulateFailure` is the sandbox's "decline" button.
  final void Function(PaymentMethod method, {required bool simulateFailure}) onPay;

  @override
  State<PayInvoicePanel> createState() => _PayInvoicePanelState();
}

class _PayInvoicePanelState extends State<PayInvoicePanel> {
  PayChoice _choice = PayChoice.mobileBanking;

  Future<void> _pay() async {
    final method = _choice == PayChoice.card ? PaymentMethod.card : PaymentMethod.mobileBanking;
    final outcome = await showGlassDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sandbox payment'),
        content: Text(
          'Test mode: no real money moves and no card or account details are needed.\n\n'
          'Pay ${formatBdt(widget.balance)} by ${method.label.toLowerCase()}?',
        ),
        actions: [
          TextButton(
            key: const Key('sandbox-fail'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Simulate a decline'),
          ),
          FilledButton(
            key: const Key('sandbox-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm payment'),
          ),
        ],
      ),
    );
    if (outcome == null) return;
    widget.onPay(method, simulateFailure: !outcome);
  }

  @override
  Widget build(BuildContext context) {
    Widget option(PayChoice c, IconData icon, String label, String hint) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        key: Key('pay-option-${c.name}'),
        onTap: () => setState(() => _choice = c),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(hint, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
            ),
            Icon(
              _choice == c ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: _choice == c ? AppColors.primary : AppColors.muted,
            ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 16, bottom: 8),
          child: Text('Payment method', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
        option(PayChoice.mobileBanking, Icons.phone_iphone, 'Mobile banking', 'bKash / Nagad · sandbox'),
        option(PayChoice.card, Icons.credit_card, 'Card', 'Visa / Mastercard · sandbox'),
        option(PayChoice.atGarage, Icons.storefront_outlined, 'Cash at garage', 'Pay at the counter when you collect'),
        const SizedBox(height: 4),
        if (_choice == PayChoice.atGarage)
          const AppCard(
            key: Key('pay-at-garage-note'),
            child: Text('Pay at the garage when you collect your vehicle. The garage records it and your invoice '
                'updates here.'),
          )
        else
          FilledButton.icon(
            key: const Key('pay-now'),
            onPressed: widget.busy ? null : _pay,
            icon: const Icon(Icons.lock_outline),
            label: Text('Pay ${formatBdt(widget.balance)}'),
          ),
      ],
    );
  }
}
