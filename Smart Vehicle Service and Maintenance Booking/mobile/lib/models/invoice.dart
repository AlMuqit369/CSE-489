import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'quotation.dart';

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
double _num(Object? v) => v == null ? 0 : (v as num).toDouble();
double _round2(double v) => (v * 100).roundToDouble() / 100;

enum InvoiceStatus {
  issued('issued', 'Unpaid', AppColors.pending),
  partiallyPaid('partially_paid', 'Part paid', AppColors.pending),
  paid('paid', 'Paid', Color(0xFF2E7D32)),
  voided('void', 'Void', AppColors.muted);

  const InvoiceStatus(this.apiValue, this.label, this.color);

  final String apiValue;
  final String label;
  final Color color;

  bool get isOpen => this == issued || this == partiallyPaid;

  static InvoiceStatus? fromApi(String? v) {
    for (final s in values) {
      if (s.apiValue == v) return s;
    }
    return null;
  }
}

enum PaymentMethod {
  cash('cash', 'Cash', Icons.payments_outlined),
  card('card', 'Card', Icons.credit_card),
  mobileBanking('mobile_banking', 'Mobile banking', Icons.phone_iphone);

  const PaymentMethod(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static PaymentMethod fromApi(String? v) =>
      values.firstWhere((m) => m.apiValue == v, orElse: () => PaymentMethod.cash);
}

enum PaymentStatus {
  pending('pending', 'Pending', AppColors.pending),
  succeeded('succeeded', 'Received', Color(0xFF2E7D32)),
  failed('failed', 'Failed', AppColors.error),
  refunded('refunded', 'Refunded', AppColors.muted);

  const PaymentStatus(this.apiValue, this.label, this.color);

  final String apiValue;
  final String label;
  final Color color;

  static PaymentStatus fromApi(String? v) =>
      values.firstWhere((s) => s.apiValue == v, orElse: () => PaymentStatus.pending);
}

/// Money received (or a failed attempt) against an invoice.
class Payment {
  const Payment({
    required this.id,
    required this.method,
    required this.status,
    required this.amount,
    required this.createdAt,
    this.online = false,
    this.reference,
    this.note,
    this.recordedBy,
  });

  final int id;
  final PaymentMethod method;
  final PaymentStatus status;
  final double amount;

  /// Paid by the customer through the sandbox gateway (not at the counter).
  final bool online;
  final String? reference;
  final String? note;
  final String? recordedBy;
  final DateTime createdAt;

  String get description => online ? '${method.label} · online (sandbox)' : '${method.label} at the garage';

  factory Payment.fromJson(Map<String, dynamic> json) => Payment(
    id: (json['id'] as num).toInt(),
    method: PaymentMethod.fromApi(json['method'] as String?),
    status: PaymentStatus.fromApi(json['status'] as String?),
    amount: _num(json['amount']),
    online: json['channel'] == 'online_sandbox',
    reference: json['transaction_reference'] as String?,
    note: json['note'] as String?,
    recordedBy: json['recorded_by'] as String?,
    createdAt: _date(json['created_at']) ?? DateTime.now(),
  );
}

/// The garage's final bill for a booking. Totals come from the API.
class Invoice {
  const Invoice({
    required this.id,
    required this.number,
    required this.status,
    required this.items,
    required this.subtotal,
    required this.total,
    required this.amountPaid,
    this.discount = 0,
    this.taxPercent = 0,
    this.taxAmount = 0,
    this.notes,
    this.warrantyMonths,
    this.issuedAt,
    this.dueAt,
    this.paidAt,
    this.payments = const [],
  });

  final int id;
  final String number;
  final InvoiceStatus status;
  final List<QuotationItem> items;
  final double subtotal;
  final double discount;
  final double taxPercent;
  final double taxAmount;
  final double total;
  final double amountPaid;
  final String? notes;

  /// Warranty on the work, if the garage gives one.
  final int? warrantyMonths;
  final DateTime? issuedAt;
  final DateTime? dueAt;
  final DateTime? paidAt;

  /// Newest first, failed attempts included.
  final List<Payment> payments;

  double get balance => _round2(total - amountPaid);

  factory Invoice.fromJson(Map<String, dynamic> json) => Invoice(
    id: (json['id'] as num).toInt(),
    number: json['invoice_number'] as String? ?? '',
    status: InvoiceStatus.fromApi(json['status'] as String?) ?? InvoiceStatus.issued,
    items: (json['items'] as List? ?? const []).map((i) => QuotationItem.fromJson(i as Map<String, dynamic>)).toList(),
    subtotal: _num(json['subtotal']),
    discount: _num(json['discount_amount']),
    taxPercent: _num(json['tax_percent']),
    taxAmount: _num(json['tax_amount']),
    total: _num(json['total_amount']),
    amountPaid: _num(json['amount_paid']),
    notes: json['notes'] as String?,
    warrantyMonths: (json['warranty_months'] as num?)?.toInt(),
    issuedAt: _date(json['issued_at']),
    dueAt: _date(json['due_at']),
    paidAt: _date(json['paid_at']),
    payments: (json['payments'] as List? ?? const [])
        .map((p) => Payment.fromJson(p as Map<String, dynamic>))
        .toList(),
  );
}

/// What a new invoice starts from (sent by the API): the approved
/// quotation's lines and tax, or the booked service at its listed price.
class InvoiceDraft {
  const InvoiceDraft({required this.items, this.taxPercent = 0, this.fromQuotation = false});

  final List<QuotationItem> items;
  final double taxPercent;
  final bool fromQuotation;

  factory InvoiceDraft.fromJson(Map<String, dynamic> json) => InvoiceDraft(
    items: (json['items'] as List? ?? const []).map((i) => QuotationItem.fromJson(i as Map<String, dynamic>)).toList(),
    taxPercent: _num(json['tax_percent']),
    fromQuotation: json['quotation_id'] != null,
  );
}

/// The invoice the garage owner is about to issue. The totals here are only
/// a preview; the API works them out again.
class InvoiceInput {
  const InvoiceInput({
    required this.items,
    this.taxPercent = 0,
    this.discount = 0,
    this.dueDays = 0,
    this.warrantyMonths = 0,
    this.notes,
  });

  final List<QuotationItem> items;
  final double taxPercent;
  final double discount;
  final int dueDays;

  /// 0 for no warranty.
  final int warrantyMonths;
  final String? notes;

  double get subtotal => _round2(items.fold(0.0, (a, i) => a + i.lineTotal));
  double get appliedDiscount => discount.clamp(0, subtotal).toDouble();
  double get taxAmount => _round2((subtotal - appliedDiscount) * taxPercent / 100);
  double get total => _round2(subtotal - appliedDiscount + taxAmount);

  Map<String, dynamic> toJson() => {
    'items': items.map((i) => i.toJson()).toList(),
    'tax_percent': taxPercent,
    'discount_amount': discount,
    'due_days': dueDays,
    'warranty_months': warrantyMonths,
    'notes': notes ?? '',
  };
}

/// A payment the garage received at the counter.
class PaymentInput {
  const PaymentInput({required this.amount, required this.method, this.reference, this.note});

  final double amount;
  final PaymentMethod method;
  final String? reference;
  final String? note;

  Map<String, dynamic> toJson() => {
    'amount': amount,
    'method': method.apiValue,
    'transaction_reference': reference ?? '',
    'note': note ?? '',
  };
}
