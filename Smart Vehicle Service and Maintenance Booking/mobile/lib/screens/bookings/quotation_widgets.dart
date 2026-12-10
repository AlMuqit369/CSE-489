import 'package:flutter/material.dart';

import '../../models/quotation.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

String _dateTime(DateTime d) => '${d.day} ${monthShort(d)} ${d.year}, ${formatTime(d)}';

String _qty(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);

/// The garage's inspection report: summary, mileage and checklist findings.
class InspectionCard extends StatelessWidget {
  const InspectionCard({super.key, required this.inspection});

  final Inspection inspection;

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    return AppCard(
      key: const Key('inspection-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in FindingCondition.values.reversed)
                if (i.count(c) > 0)
                  StatusPill(label: '${i.count(c)} ${c.label.toLowerCase()}', color: c.color, icon: c.icon),
              if (i.odometerKm != null)
                StatusPill(label: formatKm(i.odometerKm!), color: AppColors.primary, icon: Icons.speed),
            ],
          ),
          const SizedBox(height: 10),
          Text(i.summary, key: const Key('inspection-summary-text')),
          if (i.inspectedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              ['Inspected ${_dateTime(i.inspectedAt!)}', if (i.inspectedBy != null) i.inspectedBy!].join(' · '),
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
          if (i.findings.isNotEmpty) ...[
            const Divider(height: 24),
            for (final f in i.findings)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(f.condition.icon, color: f.condition.color, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: f.itemName,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                TextSpan(
                                  text: '  ${f.condition.label}',
                                  style: TextStyle(color: f.condition.color, fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          if (f.notes != null && f.notes!.isNotEmpty) Text(f.notes!),
                          if (f.recommendedAction != null && f.recommendedAction!.isNotEmpty)
                            Text('Recommended: ${f.recommendedAction}', style: const TextStyle(color: AppColors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// One quotation version with its lines and totals.
class QuotationCard extends StatelessWidget {
  const QuotationCard({super.key, required this.quotation, this.forCustomer = true});

  final Quotation quotation;

  /// Words the customer's own note as "You asked" instead of "Customer".
  final bool forCustomer;

  @override
  Widget build(BuildContext context) {
    final q = quotation;
    return AppCard(
      key: Key('quotation-${q.version}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Version ${q.version}', style: Theme.of(context).textTheme.titleMedium)),
              StatusPill(label: q.status.label, color: q.status.color),
            ],
          ),
          if (q.sentAt != null)
            Text('Sent ${_dateTime(q.sentAt!)}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          const Divider(height: 20),
          for (final item in q.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(item.type.icon, size: 18, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.description),
                        Text(
                          '${item.type.label} · ${_qty(item.quantity)} × ${formatBdt(item.unitPrice)}',
                          style: const TextStyle(color: AppColors.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Text(formatBdt(item.lineTotal)),
                ],
              ),
            ),
          const Divider(height: 16),
          if (q.laborTotal > 0) _row('Labour', q.laborTotal),
          if (q.partsTotal > 0) _row('Parts', q.partsTotal),
          if (q.otherCharges > 0) _row('Other charges', q.otherCharges),
          if (q.taxAmount > 0) _row('Tax (${_qty(q.taxPercent)}%)', q.taxAmount),
          const SizedBox(height: 4),
          Row(
            children: [
              const Expanded(
                child: Text('Total', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
              Text(
                formatBdt(q.grandTotal),
                key: Key('quotation-total-${q.version}'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.primaryDark),
              ),
            ],
          ),
          if (q.estimatedMinutes != null || (q.validUntil != null && q.status == QuotationStatus.sent)) ...[
            const SizedBox(height: 8),
            Text(
              [
                if (q.estimatedMinutes != null) 'Takes about ${formatMinutes(q.estimatedMinutes!)}',
                if (q.validUntil != null && q.status == QuotationStatus.sent) 'Valid until ${_dateTime(q.validUntil!)}',
              ].join(' · '),
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
          if (q.garageNote != null && q.garageNote!.isNotEmpty) _note(Icons.garage_outlined, 'Garage: ${q.garageNote}'),
          if (q.customerNote != null && q.customerNote!.isNotEmpty)
            _note(Icons.person_outline, '${forCustomer ? 'You' : 'Customer'}: ${q.customerNote}'),
        ],
      ),
    );
  }

  Widget _row(String label, double amount) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.muted)),
        ),
        Text(formatBdt(amount), style: const TextStyle(color: AppColors.muted)),
      ],
    ),
  );

  Widget _note(IconData icon, String text) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(12)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.primary),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
