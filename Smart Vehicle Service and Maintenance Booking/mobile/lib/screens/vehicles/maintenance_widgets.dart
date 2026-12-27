import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/maintenance.dart';
import '../../models/vehicle.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';

/// "12 Jan 2027"
String shortDate(DateTime d) => '${d.day} ${monthShort(d)} ${d.year}';

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// When a reminder is due, e.g. "Due in 5 days · at 47,000 km (300 km to go)".
String reminderDueText(Reminder r) {
  if (r.completed) {
    return [
      if (r.completedAt != null) 'Done ${shortDate(r.completedAt!)}',
      if (r.completedKm != null) 'at ${formatKm(r.completedKm!)}',
    ].join(' ');
  }
  final parts = <String>[];
  final d = r.daysLeft;
  if (r.dueDate != null) {
    if (d == null) {
      parts.add('Due ${shortDate(r.dueDate!)}');
    } else if (d < 0) {
      parts.add('${_days(-d)} overdue');
    } else if (d == 0) {
      parts.add('Due today');
    } else if (d == 1) {
      parts.add('Due tomorrow');
    } else if (d <= 30) {
      parts.add('Due in ${_days(d)}');
    } else {
      parts.add('Due ${shortDate(r.dueDate!)}');
    }
  }
  if (r.dueKm != null) {
    final at = '${parts.isEmpty ? 'Due at' : 'or at'} ${formatKm(r.dueKm!)}';
    final k = r.kmLeft;
    if (k == null) {
      parts.add(at);
    } else if (k <= 0) {
      parts.add('$at (${k == 0 ? 'reached' : '${formatKm(-k)} past'})');
    } else {
      parts.add('$at (${formatKm(k)} to go)');
    }
  }
  return parts.join(' · ');
}

/// "Every 6 months or 5,000 km", or null if it does not repeat.
String? repeatText(Reminder r) {
  if (!r.repeats) return null;
  return 'Every ${[
    if (r.repeatMonths != null) r.repeatMonths == 1 ? 'month' : '${r.repeatMonths} months',
    if (r.repeatKm != null) formatKm(r.repeatKm!),
  ].join(' or ')}';
}

class UrgencyPill extends StatelessWidget {
  const UrgencyPill(this.urgency, {super.key});

  final ReminderUrgency urgency;

  @override
  Widget build(BuildContext context) => StatusPill(label: urgency.label, color: urgency.color, icon: urgency.icon);
}

/// An active or done reminder. [onDone], [onEdit] and [onDelete] are left
/// out for done reminders.
class ReminderTile extends StatelessWidget {
  const ReminderTile({super.key, required this.reminder, this.onDone, this.onEdit, this.onDelete});

  final Reminder reminder;
  final VoidCallback? onDone;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final r = reminder;
    final color = r.urgency?.color ?? AppColors.muted;
    final repeat = repeatText(r);
    return AppCard(
      key: Key('reminder-${r.id}'),
      onTap: onEdit,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(r.completed ? Icons.check : (r.urgency?.icon ?? Icons.notifications_none), size: 20, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                const SizedBox(height: 2),
                Text(
                  reminderDueText(r),
                  style: TextStyle(
                    color: r.urgency == ReminderUrgency.overdue ? AppColors.error : AppColors.muted,
                    fontWeight: r.urgency == ReminderUrgency.overdue ? FontWeight.w600 : null,
                  ),
                ),
                if (repeat != null || (r.notes ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [?repeat, if ((r.notes ?? '').isNotEmpty) r.notes!].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ),
              ],
            ),
          ),
          if (onDone != null)
            IconButton(
              key: Key('reminder-done-${r.id}'),
              tooltip: 'Mark done',
              onPressed: onDone,
              icon: const Icon(Icons.task_alt, color: AppColors.primary),
            ),
          if (onEdit != null || onDelete != null)
            PopupMenuButton<String>(
              key: Key('reminder-menu-${r.id}'),
              tooltip: 'Reminder options',
              onSelected: (v) => v == 'edit' ? onEdit?.call() : onDelete?.call(),
              itemBuilder: (_) => [
                if (onEdit != null) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                if (onDelete != null) const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
        ],
      ),
    );
  }
}

/// One service in the history. [onTap] edits it (customer-logged entries only).
class ServiceRecordTile extends StatelessWidget {
  const ServiceRecordTile({super.key, required this.record, this.onTap});

  final ServiceRecord record;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = record;
    return AppCard(
      key: Key('record-${r.id}'),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(color: AppColors.sage, borderRadius: BorderRadius.circular(12)),
            child: Column(
              children: [
                Text(
                  '${r.serviceDate.day}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                ),
                Text(monthShort(r.serviceDate), style: const TextStyle(fontSize: 12, color: AppColors.primary)),
                Text('${r.serviceDate.year}', style: const TextStyle(fontSize: 10, color: AppColors.muted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                if ((r.garageName ?? '').isNotEmpty)
                  Text(r.garageName!, style: const TextStyle(color: AppColors.muted)),
                if ((r.notes ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      r.notes!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (r.odometerKm != null)
                      StatusPill(label: formatKm(r.odometerKm!), color: AppColors.primaryDark, icon: Icons.speed),
                    if (r.cost != null) StatusPill(label: formatBdt(r.cost!), color: AppColors.primaryDark),
                    if (r.warrantyUntil != null)
                      StatusPill(
                        key: Key('record-warranty-${r.id}'),
                        label: r.underWarranty
                            ? 'Warranty to ${shortDate(r.warrantyUntil!)}'
                            : 'Warranty ended ${shortDate(r.warrantyUntil!)}',
                        color: r.underWarranty ? AppColors.primary : AppColors.muted,
                        icon: Icons.verified_user_outlined,
                      ),
                    StatusPill(
                      label: r.fromBooking ? 'Booked · ${r.bookingCode ?? 'in app'}' : 'Logged by you',
                      color: r.fromBooking ? AppColors.pending : AppColors.muted,
                      icon: r.fromBooking ? Icons.receipt_long_outlined : Icons.edit_note,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Section title with an optional action on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        ?action,
      ],
    ),
  );
}

final _digits = [FilteringTextInputFormatter.digitsOnly];

/// Asks for the odometer reading. Returns null if cancelled.
Future<int?> askMileage(BuildContext context, Vehicle vehicle) => showGlassDialog<int>(
  context: context,
  builder: (_) => _MileageDialog(vehicle: vehicle),
);

class _MileageDialog extends StatefulWidget {
  const _MileageDialog({required this.vehicle});

  final Vehicle vehicle;

  @override
  State<_MileageDialog> createState() => _MileageDialogState();
}

class _MileageDialogState extends State<_MileageDialog> {
  late final _km = TextEditingController(text: widget.vehicle.mileageKm?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  void _save() {
    final km = int.tryParse(_km.text.trim());
    final current = widget.vehicle.mileageKm;
    setState(() {
      _error = km == null
          ? 'Enter the odometer in km.'
          : (current != null && km < current ? 'It was ${formatKm(current)}. Edit the vehicle to fix a mistake.' : null);
    });
    if (_error == null) Navigator.pop(context, km);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Update mileage'),
    content: TextField(
      key: const Key('mileage-field'),
      controller: _km,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: _digits,
      decoration: InputDecoration(labelText: 'Odometer (km)', errorText: _error, errorMaxLines: 2),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('mileage-save'), onPressed: _save, child: const Text('Save')),
    ],
  );
}

/// What the customer said when marking a reminder done.
typedef ReminderDoneAnswer = ({int? odometerKm, bool addToHistory});

/// Asks for the reading when the work was done, and whether to log it.
Future<ReminderDoneAnswer?> askReminderDone(BuildContext context, Reminder reminder, Vehicle vehicle) =>
    showGlassDialog<ReminderDoneAnswer>(
      context: context,
      builder: (_) => _DoneDialog(reminder: reminder, vehicle: vehicle),
    );

class _DoneDialog extends StatefulWidget {
  const _DoneDialog({required this.reminder, required this.vehicle});

  final Reminder reminder;
  final Vehicle vehicle;

  @override
  State<_DoneDialog> createState() => _DoneDialogState();
}

class _DoneDialogState extends State<_DoneDialog> {
  late final _km = TextEditingController(text: widget.vehicle.mileageKm?.toString() ?? '');
  bool _log = true;
  String? _error;

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  void _save() {
    final text = _km.text.trim();
    final km = text.isEmpty ? null : int.tryParse(text);
    final current = widget.vehicle.mileageKm;
    setState(() {
      _error = text.isNotEmpty && km == null
          ? 'Enter the odometer in km.'
          : (km != null && current != null && km < current ? 'The vehicle is already at ${formatKm(current)}.' : null);
    });
    if (_error == null) Navigator.pop(context, (odometerKm: km, addToHistory: _log));
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reminder;
    return AlertDialog(
      title: Text('${r.title} done?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('done-odometer'),
            controller: _km,
            keyboardType: TextInputType.number,
            inputFormatters: _digits,
            decoration: InputDecoration(
              labelText: 'Odometer now (km, optional)',
              errorText: _error,
              errorMaxLines: 2,
            ),
          ),
          CheckboxListTile(
            key: const Key('done-log'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _log,
            onChanged: (v) => setState(() => _log = v ?? false),
            title: const Text('Add to service history'),
          ),
          if (r.repeats)
            Text(
              'The next one is set ${repeatText(r)!.toLowerCase()} from now.',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('done-confirm'), onPressed: _save, child: const Text('Mark done')),
      ],
    );
  }
}

/// Asks before deleting. Returns true to go ahead.
Future<bool> confirmDelete(BuildContext context, {required String title, required String message}) async =>
    await showGlassDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('confirm-delete'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ==
    true;
