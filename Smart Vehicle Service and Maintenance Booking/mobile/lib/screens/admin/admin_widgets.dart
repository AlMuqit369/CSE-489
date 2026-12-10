import 'package:flutter/material.dart';

import '../../models/admin.dart';
import '../../models/garage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// "8 Dec 2026, 10:30 AM"
String formatDateTime(DateTime d) => '${d.day} ${monthShort(d)} ${d.year}, ${formatTime(d)}';

Color garageStatusColor(GarageStatus s) => switch (s) {
      GarageStatus.verified => AppColors.primary,
      GarageStatus.pending => AppColors.accent,
      GarageStatus.rejected => AppColors.error,
      GarageStatus.suspended => AppColors.error,
    };

class GarageStatusPill extends StatelessWidget {
  const GarageStatusPill(this.status, {super.key});

  final GarageStatus status;

  @override
  Widget build(BuildContext context) => StatusPill(
        label: status.label,
        color: garageStatusColor(status),
        icon: switch (status) {
          GarageStatus.verified => Icons.verified,
          GarageStatus.pending => Icons.hourglass_top,
          GarageStatus.rejected => Icons.cancel_outlined,
          GarageStatus.suspended => Icons.block,
        },
      );
}

/// Asks the admin to confirm an action, optionally with a reason.
/// Returns null if cancelled, otherwise the (possibly empty) reason.
Future<String?> askForReason(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool reasonRequired = true,
  bool askReason = true,
  bool destructive = true,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      reasonRequired: reasonRequired,
      askReason: askReason,
      destructive: destructive,
    ),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.reasonRequired,
    required this.askReason,
    required this.destructive,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final bool reasonRequired;
  final bool askReason;
  final bool destructive;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_reason.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.message),
            if (widget.askReason) ...[
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('reason-field'),
                controller: _reason,
                autofocus: true,
                maxLines: 3,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: widget.reasonRequired ? 'Reason' : 'Note (optional)',
                  hintText: widget.reasonRequired ? 'Shown to the account owner' : null,
                ),
                validator: (v) =>
                    widget.reasonRequired && (v ?? '').trim().isEmpty ? 'Enter a reason.' : null,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('reason-confirm'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            backgroundColor: widget.destructive ? AppColors.error : AppColors.primary,
          ),
          onPressed: _confirm,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// One audit-log line: what happened, to what, by whom and when.
class AuditEntryTile extends StatelessWidget {
  const AuditEntryTile({super.key, required this.entry, this.showTarget = true});

  final AuditEntry entry;
  final bool showTarget;

  IconData get _icon => switch (entry.targetType) {
        'garage' => Icons.storefront_outlined,
        'user' => Icons.person_outline,
        'service' => Icons.build_outlined,
        _ => Icons.history,
      };

  @override
  Widget build(BuildContext context) {
    final color = entry.isNegative ? AppColors.error : AppColors.primary;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(_icon, color: color, size: 20),
      ),
      title: Text(
        showTarget && entry.targetLabel != null ? '${entry.title}: ${entry.targetLabel}' : entry.title,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entry.note != null) Text(entry.note!),
          Text(
            [if (entry.actorName != null) 'By ${entry.actorName}', formatDateTime(entry.createdAt)].join(' · '),
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Horizontal list of filter chips; [selected] is compared with ==.
class FilterChips<T> extends StatelessWidget {
  const FilterChips({super.key, required this.options, required this.selected, required this.onSelected});

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          for (final e in options.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(e.value),
                selected: e.key == selected,
                showCheckmark: false,
                onSelected: (_) => onSelected(e.key),
              ),
            ),
        ],
      ),
    );
  }
}

/// Search box with a clear button, used on the admin lists.
class AdminSearchField extends StatelessWidget {
  const AdminSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          controller: controller,
          textInputAction: TextInputAction.search,
          onChanged: onChanged,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: onClear),
          ),
        ),
      ),
    );
  }
}
