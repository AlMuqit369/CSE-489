import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/booking.dart';
import '../../models/mechanic.dart';
import '../../services/api_client.dart';
import '../../services/garage_api.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// Garage owner: choose which mechanic gets the job. Returns the chosen
/// mechanic's id and an optional note for them, or null if dismissed.
Future<(int, String)?> pickMechanic(BuildContext context, {int? currentId}) {
  return showModalBottomSheet<(int, String)>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _MechanicPicker(currentId: currentId),
  );
}

class _MechanicPicker extends StatefulWidget {
  const _MechanicPicker({this.currentId});

  final int? currentId;

  @override
  State<_MechanicPicker> createState() => _MechanicPickerState();
}

class _MechanicPickerState extends State<_MechanicPicker> {
  final _note = TextEditingController();
  List<Mechanic>? _mechanics;
  String? _error;
  int? _selected;

  @override
  void initState() {
    super.initState();
    context.read<GarageApi>().mechanics().then((list) {
      if (mounted) setState(() => _mechanics = list.where((m) => m.isActive).toList());
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load mechanics.');
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = _mechanics;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.currentId == null ? 'Assign a mechanic' : 'Change mechanic',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (list == null && _error == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (list == null)
            Text(_error!, style: const TextStyle(color: AppColors.error))
          else if (list.isEmpty)
            const Text(
              'You have no active mechanics. Add them from My garage → Mechanics.',
              style: TextStyle(color: AppColors.muted),
            )
          else ...[
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final m in list)
                    ListTile(
                      key: Key('pick-mechanic-${m.id}'),
                      contentPadding: EdgeInsets.zero,
                      enabled: m.id != widget.currentId,
                      leading: CircleAvatar(
                        backgroundColor: AppColors.mintDeep,
                        child: Text(m.initials, style: const TextStyle(color: AppColors.primaryDark)),
                      ),
                      title: Text(m.fullName),
                      subtitle: Text([
                        if (m.id == widget.currentId) 'On this job',
                        if (m.specialty != null) m.specialty!,
                        m.activeJobs == 0 ? 'Free' : '${m.activeJobs} open job${m.activeJobs == 1 ? '' : 's'}',
                      ].join(' · ')),
                      trailing: Icon(
                        _selected == m.id ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: _selected == m.id ? AppColors.primary : AppColors.muted,
                      ),
                      onTap: () => setState(() => _selected = m.id),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('assign-note'),
              controller: _note,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Note for the mechanic (optional)',
                hintText: 'e.g. Customer says the brakes squeal',
              ),
            ),
            FilledButton(
              key: const Key('assign-confirm'),
              onPressed: _selected == null ? null : () => Navigator.pop(context, (_selected!, _note.text.trim())),
              child: const Text('Assign job'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Garage owner or mechanic: write a progress note. Returns the message and
/// an optional percentage, or null if dismissed.
Future<(String, int?)?> askRepairUpdate(BuildContext context, {int? currentProgress}) {
  return showDialog<(String, int?)>(
    context: context,
    builder: (_) => _RepairUpdateDialog(currentProgress: currentProgress),
  );
}

class _RepairUpdateDialog extends StatefulWidget {
  const _RepairUpdateDialog({this.currentProgress});

  final int? currentProgress;

  @override
  State<_RepairUpdateDialog> createState() => _RepairUpdateDialogState();
}

class _RepairUpdateDialogState extends State<_RepairUpdateDialog> {
  final _message = TextEditingController();
  late double _progress = (widget.currentProgress ?? 0).toDouble();
  bool _withProgress = true;
  String? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _message.text.trim();
    if (text.length < 3) {
      setState(() => _error = 'Describe the progress (at least 3 characters).');
      return;
    }
    Navigator.pop(context, (text, _withProgress ? _progress.round() : null));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Post a progress update'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('The customer sees this on their booking.', style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('update-message'),
              controller: _message,
              maxLength: 1000,
              maxLines: 3,
              minLines: 2,
              decoration: InputDecoration(
                labelText: 'What has been done?',
                hintText: 'e.g. Old pads removed, fitting the new ones',
                errorText: _error,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            SwitchListTile(
              key: const Key('update-with-progress'),
              contentPadding: EdgeInsets.zero,
              title: Text(_withProgress ? 'Progress: ${_progress.round()}%' : 'Progress not changed'),
              value: _withProgress,
              onChanged: (v) => setState(() => _withProgress = v),
            ),
            if (_withProgress)
              Slider(
                key: const Key('update-progress'),
                value: _progress,
                max: 100,
                divisions: 20,
                label: '${_progress.round()}%',
                onChanged: (v) => setState(() => _progress = v),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('update-send'), onPressed: _submit, child: const Text('Post update')),
      ],
    );
  }
}

/// Progress bar and the list of progress notes, newest first.
class RepairProgressCard extends StatelessWidget {
  const RepairProgressCard({super.key, required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final done = b.status == BookingStatus.completed ||
        b.status == BookingStatus.readyForPickup ||
        b.status == BookingStatus.delivered;
    final percent = done ? 100 : b.progressPercent;
    return AppCard(
      key: const Key('repair-progress'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (percent != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(done ? 'Repair finished' : 'Repair progress',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Text('$percent%', key: const Key('repair-percent'),
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: percent / 100,
                minHeight: 10,
                backgroundColor: AppColors.mintDeep,
              ),
            ),
            if (b.repairUpdates.isNotEmpty) const SizedBox(height: 16),
          ],
          if (b.repairUpdates.isEmpty && percent == null)
            const Text('No progress updates yet.', style: TextStyle(color: AppColors.muted)),
          for (var i = 0; i < b.repairUpdates.length; i++) ...[
            if (i > 0) const Divider(height: 20),
            _UpdateRow(update: b.repairUpdates[i]),
          ],
        ],
      ),
    );
  }
}

class _UpdateRow extends StatelessWidget {
  const _UpdateRow({required this.update});

  final RepairUpdate update;

  @override
  Widget build(BuildContext context) {
    final u = update;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.build_circle_outlined, color: AppColors.primary, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(u.message),
              const SizedBox(height: 2),
              Text(
                [
                  '${formatDate(u.createdAt)} ${formatTime(u.createdAt)}',
                  if (u.updatedBy != null) u.updatedBy!,
                  if (u.progressPercent != null) '${u.progressPercent}%',
                ].join(' · '),
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
