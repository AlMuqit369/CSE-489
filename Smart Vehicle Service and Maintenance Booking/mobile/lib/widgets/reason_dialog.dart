import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'glass.dart';

/// Asks the user to confirm an action, optionally with a reason.
/// Returns null if cancelled, otherwise the (possibly empty) reason.
Future<String?> askForReason(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool reasonRequired = true,
  bool askReason = true,
  bool destructive = true,
  String? reasonLabel,
  String? reasonHint,
  String requiredMessage = 'Enter a reason.',
}) {
  return showGlassDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      reasonRequired: reasonRequired,
      askReason: askReason,
      destructive: destructive,
      reasonLabel: reasonLabel,
      reasonHint: reasonHint,
      requiredMessage: requiredMessage,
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
    this.reasonLabel,
    this.reasonHint,
    this.requiredMessage = 'Enter a reason.',
  });

  final String title;
  final String message;
  final String confirmLabel;
  final bool reasonRequired;
  final bool askReason;
  final bool destructive;
  final String? reasonLabel;
  final String? reasonHint;
  final String requiredMessage;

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
                  labelText: widget.reasonLabel ?? (widget.reasonRequired ? 'Reason' : 'Note (optional)'),
                  hintText: widget.reasonHint ?? (widget.reasonRequired ? 'Shown to the account owner' : null),
                ),
                validator: (v) => widget.reasonRequired && (v ?? '').trim().isEmpty ? widget.requiredMessage : null,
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
