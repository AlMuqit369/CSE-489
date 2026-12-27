import 'package:flutter/material.dart';

import '../../models/admin.dart';
import '../../models/garage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

export '../../widgets/reason_dialog.dart';

/// "8 Dec 2026, 10:30 AM"
String formatDateTime(DateTime d) => '${d.day} ${monthShort(d)} ${d.year}, ${formatTime(d)}';

Color garageStatusColor(GarageStatus s) => switch (s) {
      GarageStatus.verified => AppColors.primary,
      GarageStatus.pending => AppColors.pending,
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
