import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
double _num(Object? v) => v == null ? 0 : (v as num).toDouble();

/// Condition of one checklist item in an inspection report.
enum FindingCondition {
  good('good', 'Good', Color(0xFF2E7D32), Icons.check_circle_outline),
  attention('attention', 'Needs attention', AppColors.pending, Icons.error_outline),
  urgent('urgent', 'Urgent', AppColors.error, Icons.warning_amber_rounded);

  const FindingCondition(this.apiValue, this.label, this.color, this.icon);

  final String apiValue;
  final String label;
  final Color color;
  final IconData icon;

  static FindingCondition fromApi(String? v) =>
      values.firstWhere((c) => c.apiValue == v, orElse: () => FindingCondition.good);
}

class InspectionFinding {
  const InspectionFinding({required this.itemName, required this.condition, this.notes, this.recommendedAction});

  final String itemName;
  final FindingCondition condition;
  final String? notes;
  final String? recommendedAction;

  factory InspectionFinding.fromJson(Map<String, dynamic> json) => InspectionFinding(
    itemName: json['item_name'] as String? ?? '',
    condition: FindingCondition.fromApi(json['condition'] as String?),
    notes: json['notes'] as String?,
    recommendedAction: json['recommended_action'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'item_name': itemName,
    'condition': condition.apiValue,
    'notes': notes ?? '',
    'recommended_action': recommendedAction ?? '',
  };
}

/// The garage's inspection report for a booking.
class Inspection {
  const Inspection({
    required this.summary,
    this.odometerKm,
    this.findings = const [],
    this.inspectedAt,
    this.inspectedBy,
  });

  final String summary;
  final int? odometerKm;
  final List<InspectionFinding> findings;
  final DateTime? inspectedAt;
  final String? inspectedBy;

  int count(FindingCondition c) => findings.where((f) => f.condition == c).length;

  factory Inspection.fromJson(Map<String, dynamic> json) => Inspection(
    summary: json['summary'] as String? ?? '',
    odometerKm: (json['odometer_km'] as num?)?.toInt(),
    inspectedAt: _date(json['inspected_at']),
    inspectedBy: json['inspected_by'] as String?,
    findings: (json['findings'] as List? ?? const [])
        .map((f) => InspectionFinding.fromJson(f as Map<String, dynamic>))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'summary': summary,
    'odometer_km': odometerKm,
    'findings': findings.map((f) => f.toJson()).toList(),
  };
}

enum QuoteItemType {
  labor('labor', 'Labour', Icons.handyman_outlined),
  part('part', 'Part', Icons.settings_outlined),
  fee('fee', 'Fee', Icons.receipt_long_outlined);

  const QuoteItemType(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static QuoteItemType fromApi(String? v) =>
      values.firstWhere((t) => t.apiValue == v, orElse: () => QuoteItemType.part);
}

class QuotationItem {
  const QuotationItem({required this.type, required this.description, required this.quantity, required this.unitPrice});

  final QuoteItemType type;
  final String description;
  final double quantity;
  final double unitPrice;

  double get lineTotal => (quantity * unitPrice * 100).roundToDouble() / 100;

  factory QuotationItem.fromJson(Map<String, dynamic> json) => QuotationItem(
    type: QuoteItemType.fromApi(json['item_type'] as String?),
    description: json['description'] as String? ?? '',
    quantity: _num(json['quantity']),
    unitPrice: _num(json['unit_price']),
  );

  Map<String, dynamic> toJson() => {
    'item_type': type.apiValue,
    'description': description,
    'quantity': quantity,
    'unit_price': unitPrice,
  };
}

enum QuotationStatus {
  draft('draft', 'Draft', AppColors.muted),
  sent('sent', 'Waiting for approval', AppColors.pending),
  revisionRequested('revision_requested', 'Changes requested', AppColors.pending),
  approved('approved', 'Approved', Color(0xFF2E7D32)),
  rejected('rejected', 'Declined', AppColors.error),
  expired('expired', 'Expired', AppColors.muted);

  const QuotationStatus(this.apiValue, this.label, this.color);

  final String apiValue;
  final String label;
  final Color color;

  static QuotationStatus fromApi(String? v) =>
      values.firstWhere((s) => s.apiValue == v, orElse: () => QuotationStatus.sent);
}

/// One version of the garage's price quotation. Totals come from the API.
class Quotation {
  const Quotation({
    required this.id,
    required this.version,
    required this.status,
    required this.items,
    required this.laborTotal,
    required this.partsTotal,
    required this.otherCharges,
    required this.subtotal,
    required this.taxPercent,
    required this.taxAmount,
    required this.grandTotal,
    this.estimatedMinutes,
    this.validUntil,
    this.garageNote,
    this.customerNote,
    this.sentAt,
    this.respondedAt,
  });

  final int id;
  final int version;
  final QuotationStatus status;
  final List<QuotationItem> items;
  final double laborTotal;
  final double partsTotal;
  final double otherCharges;
  final double subtotal;
  final double taxPercent;
  final double taxAmount;
  final double grandTotal;
  final int? estimatedMinutes;
  final DateTime? validUntil;
  final String? garageNote;
  final String? customerNote;
  final DateTime? sentAt;
  final DateTime? respondedAt;

  factory Quotation.fromJson(Map<String, dynamic> json) => Quotation(
    id: (json['id'] as num).toInt(),
    version: (json['version'] as num).toInt(),
    status: QuotationStatus.fromApi(json['status'] as String?),
    items: (json['items'] as List? ?? const []).map((i) => QuotationItem.fromJson(i as Map<String, dynamic>)).toList(),
    laborTotal: _num(json['labor_total']),
    partsTotal: _num(json['parts_total']),
    otherCharges: _num(json['other_charges']),
    subtotal: _num(json['subtotal']),
    taxPercent: _num(json['tax_percent']),
    taxAmount: _num(json['tax_amount']),
    grandTotal: _num(json['grand_total']),
    estimatedMinutes: (json['estimated_minutes'] as num?)?.toInt(),
    validUntil: _date(json['valid_until']),
    garageNote: json['garage_note'] as String?,
    customerNote: json['customer_response_note'] as String?,
    sentAt: _date(json['sent_at']),
    respondedAt: _date(json['responded_at']),
  );
}

/// What the garage sends to create a new quotation version.
class QuotationDraft {
  const QuotationDraft({
    required this.items,
    this.taxPercent = 0,
    this.estimatedMinutes,
    this.validDays = 7,
    this.garageNote,
  });

  final List<QuotationItem> items;
  final double taxPercent;
  final int? estimatedMinutes;
  final int validDays;
  final String? garageNote;

  double get subtotal => items.fold(0.0, (a, i) => a + i.lineTotal);
  double get taxAmount => (subtotal * taxPercent).roundToDouble() / 100;
  double get grandTotal => subtotal + taxAmount;

  Map<String, dynamic> toJson() => {
    'items': items.map((i) => i.toJson()).toList(),
    'tax_percent': taxPercent,
    'estimated_minutes': estimatedMinutes,
    'valid_days': validDays,
    'garage_note': garageNote ?? '',
  };
}

/// The customer's answer to a quotation.
enum QuotationAnswer {
  approve('approve'),
  revise('revise'),
  reject('reject');

  const QuotationAnswer(this.apiValue);

  final String apiValue;
}

/// "90" -> "1 h 30 min"
String formatMinutes(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h >= 24 && m == 0 && h % 24 == 0) return '${h ~/ 24} day${h == 24 ? '' : 's'}';
  return m == 0 ? '$h h' : '$h h $m min';
}
